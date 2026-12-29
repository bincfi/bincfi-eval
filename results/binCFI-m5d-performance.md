# binCFI m5d performance overhead: where it goes and how to reduce it

Snapshot: binCFI m5d, commit 2fe96d9 (merge of PR#9). Measured 2026-12-24 on an i7-13650HX under WSL2. Workloads:
nginx, Redis, MariaDB, PostgreSQL 16, CPython 3.12. The binCFI repository was not modified: every variant below is
a patched copy of the m5d source.

## Summary

binCFI m5d costs 1.9-2.4× the server CPU per request in MariaDB and PostgreSQL, 2.3-4.8× in nginx and Redis, and
4.1-7.8× in CPython. Which mechanism dominates depends on the program.

1. **Databases: the shadow-stack call/return pair.** Calls and returns are 50-60% of the extra CPU in MariaDB and
   PostgreSQL. Calls cost about twice what returns cost.
2. **CPython: indirect jumps.** The interpreter's computed-goto dispatch is a checked jump-table jump that ends in
   an always-mispredicted `ret $128`. That is 94% of fib's overhead and 77% of re's.
3. **nginx and Redis: jumps and cross-module calls,** 20-45% each. Every PLT call goes through ld.so's dispatcher,
   at 8-17 ns per call.
4. **A call/return pair costs 7-10 ns in the big servers,** against 1.8-2.9 ns in a tight loop. Tuning the push
   routine does not reduce it; only removing the per-call-site stub machinery does.
5. **Kernel:** no extra system calls, context switches or page faults per request.
   - Steady-state kernel time rises 10-22%, following the larger user-space footprint.
   - Each PostgreSQL connection costs 52% more kernel time (+880 µs).

The largest levers, by measured share of the overhead removed:

- a per-site `jmp *` instead of `ret $128`: up to 78% in CPython, 10-40% in nginx and Redis;
- a fast cross-module path: 14-39%;
- for the databases, only a cheaper call/return design, bounded at 50-58%.

The Guidance section ranks them.

## Overhead distribution per benchmark

Each share is a part of the extra user CPU per request (m5d minus the original). Kernel time is shown apart.

| bench | throughput m5d/orig | user CPU m5d/orig | calls | returns | icall check | jumps | PLT + cross-module | rest | kernel extra (sys) |
|---|---|---|---|---|---|---|---|---|---|
| nginx small file | 0.65 | 2.3× | 15% | 10% | 7% | 32% | 27% | 9% | +1.3 µs/req (+20%) |
| nginx proxy | 0.64 | 2.3× | 19% | 11% | 9% | 26% | 22% | 13% | +2.1 µs/req |
| nginx regex location | 0.64 | 2.5× | 17% | 10% | 6% | 44% | 20% | 4% | +0.9 µs/req |
| nginx https | 0.44 | 3.2× | 24% | 12% | 4% | 14% | 38% | 8% | +3.5 µs/req |
| nginx gzip | 0.86 | 1.2× | 14% | 10% | 6% | 13% | 20% | 35% | +1.4 µs/req |
| Redis LRANGE 0 99 | 0.37 | 3.8× | 32% | 23% | 2% | 16% | 26% | 0% | ~0 |
| Redis MSET | 0.39 | 4.8× | 15% | 9% | 2% | 46% | 20% | 7% | ~0 |
| Redis GET -P16 | 0.41 | 4.4× | 21% | 12% | 1% | 33% | 31% | 2% | ~0 |
| MariaDB point select | 0.63 | 2.0× | 39% | 17% | 18% | 4% | 13% | 9% | +5.1 µs/req |
| MariaDB read-only | 0.54 | 2.4× | 33% | 17% | 16% | 11% | 20% | 3% | +91 µs/txn (+22%) |
| MariaDB read-write | 0.61 | 2.1× | 35% | 17% | 16% | 7% | 19% | 6% | +71 µs/txn |
| PostgreSQL select | 0.59 | 2.0× | 41% | 17% | 9% | 12% | 9% | 13% | +2.8 µs/txn |
| PostgreSQL TPC-B | 0.65 | 1.9× | 43% | 16% | 8% | 15% | 13% | 5% | +8.6 µs/txn |
| CPython fib | 1/7.0 | 7.0× | 7% | 5% | 0% | 94% | 0% | -5% | - |
| CPython re | 1/7.8 | 7.8× | 9% | 6% | 1% | 77% | 1% | 6% | - |
| CPython json | 1/4.4 | 4.4× | 21% | 15% | 1% | 15% | 47% | 0% | - |
| CPython sha256 | 1/4.1 | 4.1× | 24% | 15% | 3% | 34% | 38% | -14% | - |
| CPython composite | 1/4.8 | 4.8× | 17% | 11% | 2% | 35% | 29% | 6% | - |

How each column is computed (user CPU, every difference paired within one round):

| column | computation |
|---|---|
| calls, returns | (m5d - noss), split in the ratio of the m5d profile's call and return samples |
| icall check | m5d user time × the share of samples in the indirect-call lookup (a lower bound) |
| jumps | (m5d - jfix) + the jump-lookup samples left in `best` |
| PLT + cross-module | (m5d - xfast) + the PLT and dispatcher samples left in `best` |
| rest | the extra minus the columns above: code growth (i-cache, iTLB, BTB), table misses, sampling skid, interactions, noise |
| kernel | m5d minus original sys time |

How to read the table:
- **The pair is causal, its split is not:** the total of calls and returns is measured, but how it divides between
  them comes from profile samples.
- **PLT counts as a jump at machine level:** a PLT entry is a `jmp *GOT`. To count PLT among the jumps, add the two
  columns.
- **Negative "rest"** (fib, sha256) means the separately measured parts add up to slightly more than the total.

Two cases are left out of the table:
- **Redis SET/GET/INCR/LPUSH without pipelining** are bound by the client. Their extra CPU is under 1.2 µs per
  request, about 25% calls and returns, 30% jumps and 30% cross-module.
- **PostgreSQL connect** is mostly kernel time: +882 µs sys per connection against +532 µs user.

## Setup and method

**Three methods.**
- **Ablation variants (causal):** remove one mechanism and measure the difference.
- **Count model:** event counts per request multiplied by microbenchmark costs per event.
- **Labelled profiles:** samples bucketed by which part of the instrumentation they land in.

**Machine.** i7-13650HX (6 P + 8 E cores, 20 threads) under WSL2. WSL2 exposes no hardware PMU, so there are no
cycle, cache-miss or branch-miss counts. Profiles use the `cpu-clock` software event, user space only.

**Workloads.** Servers and load generators are pinned to separate cores:

| bench | server | load |
|---|---|---|
| nginx | 4 workers, cores 0-3 | wrk -t4 -c64 on cores 8-13: small file, index, proxy, regex location, https, gzip |
| Redis | core 0 | redis-benchmark -c50 on cores 8-11: SET, GET, INCR, LPUSH, LRANGE 0 99, MSET, GET -P16 |
| MariaDB | cores 0-5 | sysbench, 16 threads on cores 8-15: point select, oltp_read_only, oltp_read_write |
| PostgreSQL 16 | cores 0-5 | pgbench -c16 on cores 8-15: -S select, TPC-B, -C connect |
| CPython 3.12 | core 3 | fib(32), json dumps/loads, re.findall, sha256, a composite |

**Metric.** Server CPU per request: user and sys time of every server process and its descendants over the load
window. For CPython, CPU seconds per run. This counts what instrumentation adds, whether the client or the server
limits throughput.

**Rounds.** Variants run interleaved, every difference is taken within one round, and the median over rounds is
reported:
- MariaDB, PostgreSQL, CPython: 3 rounds of 8 variants;
- nginx, Redis: 5 rounds of 7 variants;
- the `ncr` test: 3 rounds of the original, m5d, `ncr` and `noss`.

**Ablation variants.** Each removes one mechanism. Every timed variant passes a functional check:
- response bodies and Redis values;
- sysbench and pgbench without errors;
- PostgreSQL error recovery;
- Python results equal to the original's.

| variant | change against m5d | what the difference measures |
|---|---|---|
| `noss` | direct call = plain `call f'`, return = plain `ret`; indirect calls keep their target check | the shadow-stack call/return mechanism and its code size |
| `jfix` | jump routines return to the site, which does its own `jmp *`, instead of ending in `ret $128` | the misprediction of `ret $128` on every tail, jump-table and unlabelled jump |
| `xfast` | a 1024-entry translation cache probed before ld.so's dispatcher | the cross-module dispatcher |
| `inl` | the shadow-stack push and return check inline instead of calls to shared routines | two call/ret pairs per call+return, against more code |
| `ncr` | the stub passes `R'-R` on the stack instead of the push routine reading it from the stub's code bytes | the data read of a code line in every call |
| `best` | jfix + inl + xfast | what remains with full protection and these fixes |
| `fwdopt` | noss + jfix + xfast | what remains without backward-edge protection |

These variants are measuring instruments, not proposals:
- `noss` drops backward-edge protection.
- `jfix` leaves a one-instruction signal window.
- `xfast`'s cache is writable by the process.

**Event counts.** A counting variant increments one counter per routine entry. The counters are read from the live
processes.

**Profiles.** Every address of every rewritten module is labelled by regenerating its assembly with binCFI's own
emitter; all modules reassemble byte-identical. With `cpu-clock`, a stall is charged to the instruction after it.
Instrumentation buckets are therefore lower bounds: a mispredicted `ret $128` is charged to the jump target in
original code.

## How m5d instruments control transfers

A direct call and its return cost 2 instructions in the original and about 38 under m5d. The logical work is small:
- compute R;
- keep R on the program stack;
- push to the shadow stack;
- check at the return.

Three requirements add the rest:
- the stack must show the original return address R;
- returns must stay paired with calls, so the return stack buffer predicts them;
- per-site code must stay small.

| branch | m5d translation | extra work per event |
|---|---|---|
| direct call | `call .Lk_S` to a per-site stub: `call __bincfi_ss_push`; `subq $(R'-R),(%rsp)`; `jmp f'` | 4 taken branches instead of 1; 3 spills and 3 reloads; SSP update; writes R and R' (twin region); reads `R'-R` from the stub's code bytes; rewrites the return slot |
| return | `call __bincfi_ret; nopl; ret` | compare R with the shadow top, load R', write R' into the return slot, pop; 3 taken branches instead of 1 |
| indirect call | the stub, then `pushq OP; call __bincfi_icall; ...; jmp *-8(%rsp)` | plus a hash lookup of the target in the module's CALL table |
| PLT call | `pushq OP; call __bincfi_plt; ...; jmp *-8(%rsp)` | the target is outside the module, so ld.so's dispatcher runs: 7 register saves, seqlock read, binary search over up to 161 modules, a 64-byte struct copy, the target module's hash lookup |
| tail, jump-table, unlabelled jump | `lea -128(%rsp),%rsp; pushq OP; call __bincfi_X` | flags save, hash lookup, then `ret $128` to the translation: always mispredicted, because the return stack buffer predicts the call site |

The call and return path, as executed (`rewrite/emit.py` `_call_with_stub`, `runtime/lookup.s`):

```
site:        call .Lk_S                 # pushes R' (the next translated instruction), enters the stub
stub .Lk_S:  call __bincfi_ss_push      # one stub per call site, out of line
             subq $(R'-R),(%rsp)        # return slot R' -> R
             jmp  f'
__bincfi_ss_push (shared, 17 instructions):
             3 spills; SSP -= 8; twin[top] = R'
             movslq 4(stub),%rdx        # R'-R read from the stub's code bytes
             shadow[top] = R' - (R'-R); 3 reloads; ret
return site: call __bincfi_ret; nopl <site>; ret
__bincfi_ret (14 instructions):
             2 spills; compare (%rsp+8) with shadow[top]; load twin R'
             write R' into the return slot; SSP += 8; 2 reloads; ret
```

| per call + return | original | m5d |
|---|---|---|
| instructions | 2 | about 38 (21 call side, 17 return side) |
| taken branches | 2 | 7 |
| stores | 1 | about 14 |
| loads | 1 | about 19 |

Where the work beyond "compute R and push it" comes from:

1. **The stack holds R, the CPU returns to R'.** The shadow entry stores both. The return must check, look up R'
   and rewrite the slot before a `ret`.
2. **A stub per call site keeps returns predicted.** The site must be a real `call` that pushes R'. Something must
   turn R' into R before the callee runs. Before M5b, calls were `push R; jmp`, and every return mispredicted.
3. **`R'-R` differs per site,** because translated code grows unevenly. No register is free to pass it, so the
   routine reads it from the stub's immediate.
4. **No register is free at a call site.** Argument registers are live, and GCC's interprocedural register
   allocation lets callers keep values in scratch registers across calls to local functions.
5. **The push is a shared routine.** An inline push makes 126-byte stubs. binCFI dropped it in M5c, and the `inl`
   variant confirms it does not pay in the servers.
6. **Thread-local state.** Every push and pop loads and stores SSP and loads the twin offset through `%gs`.

## What each fix removes

Share of the extra user CPU (m5d minus the original) that each variant removes, paired by round:

| bench | extra | jfix | noss | xfast | ncr | best | fwdopt |
|---|---|---|---|---|---|---|---|
| nginx small | 3.9 µs | 23% | 25% | 21% | -5% | 58% | 79% |
| nginx proxy | 8.6 µs | 17% | 31% | 17% | 2% | 52% | 76% |
| nginx regex | 3.5 µs | 32% | 27% | 15% | -1% | 66% | 80% |
| nginx https | 12.7 µs | 10% | 35% | 28% | -4% | 60% | 77% |
| nginx gzip | 7.1 µs | 6% | 24% | 14% | 17% | 30% | 52% |
| Redis LRANGE 0 99 | 12.8 µs | 13% | 55% | 23% | -1% | 76% | 93% |
| Redis MSET | 7.5 µs | 40% | 24% | 17% | 12% | 79% | 90% |
| Redis GET -P16 | 0.94 µs | 28% | 33% | 25% | 2% | 74% | 89% |
| MariaDB point | 22 µs | 0% | 56% | 9% | 3% | 15% | 69% |
| MariaDB read-only | 754 µs | 7% | 50% | 16% | 0% | 33% | 71% |
| MariaDB read-write | 867 µs | 3% | 52% | 15% | -4% | 29% | 71% |
| PostgreSQL select | 32 µs | 3% | 57% | 5% | -1% | 17% | 76% |
| PostgreSQL TPC-B | 224 µs | 5% | 58% | 9% | 3% | 21% | 79% |
| PostgreSQL connect | 532 µs | 5% | 48% | 27% | 4% | 46% | 82% |
| CPython composite | 0.87 s | 29% | 28% | 23% | 1% | 78% | 90% |
| CPython fib | 0.95 s | 78% | 13% | -1% | -2% | 80% | 86% |
| CPython json | 0.97 s | 12% | 36% | 39% | -1% | 76% | 85% |
| CPython re | 1.83 s | 65% | 15% | 0% | 2% | 80% | 85% |
| CPython sha256 | 1.03 s | 28% | 40% | 29% | 5% | 68% | 84% |

The `ncr` column comes from its own campaign. The nginx gzip and Redis MSET values have ranges over rounds that
include zero.

What `best` leaves shows the order of work:
- **CPython, Redis, nginx:** fixing the jumps and the cross-module path removes most of the overhead.
- **MariaDB, PostgreSQL:** the call/return pair is the bulk.

Two more results:
- **Inlining (`inl`)** saves nothing in MariaDB or PostgreSQL (-1% to +10%), because the code grows 2.5-3.3×
  instead of 1.6-2.2×.
- **Superadditivity:** in nginx, MariaDB and PostgreSQL, removing three mechanisms together saves 10-25% more than
  the three single savings added up. The shared cost is code footprint.

## Per-event costs

Cost per event in situ is each ablation's saving divided by the event count per request; the last row is a tight
loop.

| bench | ns per call/return pair | ns per jump (`ret $128` part) | ns per cross-module call (dispatcher part) |
|---|---|---|---|
| nginx small / proxy / regex / https | 3.8 / 4.5 / 4.7 / 5.6 | 13.3 / 9.8 / 13.6 / 13.8 | 15.8 / 13.8 / 12.0 / 12.9 |
| Redis LRANGE / MSET / GET -P16 | 3.5 / 3.5 / 3.8 | 12.9 / 11.0 / 13.4 | 8.5 / 7.4 / 8.8 |
| MariaDB point / ro / rw | 10.0 / 7.4 / 8.0 | too few jumps / 10.5 / 4.3 | 16.8 / 17.2 / 15.0 |
| PostgreSQL select / TPC-B | 8.3 / 9.7 | 3.2 / 5.3 | 7.6 / 16.9 |
| CPython composite / fib / json / re / sha256 | 3.3 / 4.6 / 3.8 / 3.0 / 4.6 | 10.5 / 10.4 / 7.7 / 10.5 / 20.5 | 9.2 / - / 10.5 / - / 10.8 |
| tight loop (m5d minus variant) | 1.8-2.9 | 8-11 | 11-13 |

The three kinds of event compare differently with the loop:
- **Jumps and cross-module calls** cost what they cost in a loop.
- **A call/return pair** costs about its loop cost in CPython and Redis, but 3-5× that in MariaDB and PostgreSQL.

Events per request, for scale (CPython: per run):

| bench | calls (= returns) | indirect calls | cross-module calls | jump-table jumps | tail jumps |
|---|---|---|---|---|---|
| nginx small | 259 | 73 | 51 | 44 | 25 |
| Redis LRANGE 0 99 | 2,043 | 109 | 352 | 131 | 0 |
| MariaDB read-only (per txn) | 51,130 | 18,554 | 7,073 | 2,484 | 2,856 |
| PostgreSQL TPC-B (per txn) | 13,478 | 3,092 | 1,173 | 1,981 | 174 |
| CPython fib | 26.2M | 0.2M | 0.1M | 70.8M | 0.1M |
| CPython json | 92.8M | 9.3M | 36.3M | 1.7M | 13.9M |

The count model (counts × loop costs) explains:
- **Redis and CPython:** the measured overhead fully.
- **nginx, MariaDB, PostgreSQL:** only 20-45%. The remainder is in-situ cost, mostly the call/return pair and code
  growth.

The rewritten code is 1.6-2.2× the original `.text`:

| module | code growth |
|---|---|
| nginx | 1.58× |
| libc | 1.64× |
| libcrypto | 1.66× |
| python3.12 | 1.82× |
| mariadbd | 1.87× |
| libstdc++ | 1.89× |
| postgres | 2.15× |
| libssl | 2.17× |

## Why calls cost so much

**Calls against returns.** The split cannot be causal: a return checks the entry its call pushed, and only the twin
entry translates R to R'. Two sources agree on the ratio:
- **profile samples:** in MariaDB and PostgreSQL, call samples outweigh return samples by 2.0-2.8×;
- **static counts:** about 19 instructions, 7 loads and 6 stores on the call side against 16, 6 and 4 on the return
  side, plus the stub's extra call, jump and read-modify-write.

**Where the routines' samples land:**

| bench | `__bincfi_ss_push`: share after the read of the stub's code bytes | `__bincfi_ret`: share after the shadow compare / after the twin load |
|---|---|---|
| PostgreSQL select | 32% | 20% / 18% |
| MariaDB read-only | 26% | 22% / 15% |
| nginx small | 34% | 23% / 22% |
| Redis LRANGE (one hot loop, few call sites) | 15% | 16% / 21% |

This made the code-byte read a suspect: in a big binary it could miss L1d and the dTLB at every distinct call site.

**The `ncr` test.** It removes that read:
- the stub passes `R'-R` with `pushq $imm`;
- the push routine writes R into the return slot itself and ends with `ret $8`;
- all 143,783 stubs in postgres have the new form, and `ncr` passes the functional check.

| bench | extra (m5d - orig) | call/return pair (m5d - noss) | m5d - ncr, median [min..max] | share of extra |
|---|---|---|---|---|
| nginx small | 3.95 µs | 1.30 | -0.19 [-0.24..0.22] | -5% |
| nginx https | 11.8 µs | 4.07 | -0.43 [-0.86..-0.09] | -4% |
| Redis LRANGE 0 99 | 12.6 µs | 6.60 | -0.18 [-0.67..0.58] | -1% |
| MariaDB read-only | 759 µs | 358 | -1.6 [-39..33] | 0% |
| MariaDB read-write | 875 µs | 429 | -32 [-59..-3] | -4% |
| PostgreSQL select | 30.9 µs | 16.9 | -0.19 [-0.41..-0.04] | -1% |
| PostgreSQL TPC-B | 227 µs | 124 | 7.1 [1.5..18] | 3% |
| CPython composite | 0.86 s | 0.27 | 0.01 [-0.06..0.05] | 1% |

**Result: no gain.** In `ncr`'s PostgreSQL select profile, the time just moves:
- the push routine falls from 14.5% to 9.1% of the binary's samples;
- the stubs rise from 3.9% to 6.1%;
- CPU per request is unchanged.

The stall moved; that load was not its cause. A hot instruction in a `cpu-clock` profile marks where retirement
waited, not what it waited for. Without a PMU, front-end stalls cannot be told apart from data stalls.

**What the evidence leaves.**
- **Size, not instructions:** the pair's cost grows with the binary, not with the push routine's instructions. It
  is 3-5 ns in CPython's and Redis's hot loops and 7-10 ns in PostgreSQL and MariaDB.
- **Every routine-level change failed:** inlining (`inl`) and removing the code read (`ncr`) leave the cost. Only
  removing the per-call-site stub machinery (`noss`) does.
- **The likely culprit** is that machinery in a binary whose code and branch working set already strains the front
  end:
  - 143,783 out-of-line stubs in postgres;
  - 7 taken branches per pair instead of 2, the per-site ones each needing their own BTB entries;
  - about 13 extra stores per pair.

## Kernel side

Per-request kernel counters were taken around each load window:

| bench | sys µs per request, orig → m5d | syscalls, context switches, faults per request |
|---|---|---|
| nginx small | 6.95 → 8.35 (+20%) | identical (1 read, 3 writes, no faults) |
| nginx https | 6.68 → 10.15 (+52%) | identical |
| MariaDB read-only | 427 → 519 (+22%) | identical syscalls; involuntary switches 3.12 → 3.36 per txn |
| PostgreSQL TPC-B | 160 → 174 (+9%) | minor faults 0.75 → 1.14 per txn |
| PostgreSQL connect | 1,688 → 2,570 (+52%) | minor faults 889 → 983 per connection (+11%) |

**Steady state.** binCFI makes the kernel do no extra work per request. The extra kernel time scales with the
user-space overhead and disappears in `fwdopt`. It is the kernel running on caches and TLBs that the larger user
code displaced.

**Fork-heavy servers.** PostgreSQL forks a backend per connection, and the kernel cost grows with:
- image size: page tables, and faults on rewritten code pages. The `best` variant, with 2.5-3.3× code, takes 1,117
  faults and 2,957 µs per connection;
- the sigaction hook's state updates: about 24 extra mprotect and 24 rt_sigprocmask calls per connection.

## Guidance

Ordered by expected gain. "Measured" means an ablation variant shows the gain; "estimated" means it follows from
profiles or counts.

| lever | measured or estimated gain | status |
|---|---|---|
| G1. Per-site `jmp *` instead of `ret $128`, then statically translated jump tables | 10-78% (CPython up to 78%, nginx and Redis 10-40%) | measured (`jfix`); jump tables estimated at a further 9-16% |
| G2. Translated GOT filled at load time, and a faster dispatcher for pointer calls | 14-39% (nginx, Redis, CPython json and sha256, MariaDB 15%) | measured upper bound (`xfast`) |
| G3. Check-only (CET-like) shadow stack with the push in the callee | up to 50-58% in MariaDB and PostgreSQL, 24-55% in nginx and Redis | bounded by `noss` |
| G4. Cheaper indirect-call checks | up to 16-18% in MariaDB, 8-9% in PostgreSQL | estimated |
| G5. Smaller code | part of the 3-14% rest | estimated |
| G6. Skip unchanged sigaction updates | part of +880 µs per PostgreSQL connection | estimated |

### G1. Indirect jumps

**Per-site jump.** The routine returns to its site, where the return stack buffer predicts it. The site then jumps
through its own `jmp *`, predicted per site like the original jump. That saves 10-14 ns per jump.

The measuring variant leaves a one-instruction signal window: after the site restores `%rsp`, the target lies below
the signal-safe zone. To close it:
- the routine writes the translation into a per-thread slot in the `%gs` header page;
- the site does `jmp *%gs:SLOT`;
- the binCFI signal trampoline saves and restores the slot around handlers, as it already does for SSP.

This adds no new exposure. The icall and PLT paths already jump through a translated target held in writable stack
memory.

**Statically translated jump tables** (binCFI's planned "phase B"). After the jump fix, the lookup is still 31-33%
of the samples in CPython fib and re. Where the analysis has bounded a table, do this:
- bounded means the compiler's bounds check, or a byte index into a 256-entry computed-goto table;
- emit a read-only translated copy of the table;
- jump through it under the original bounds check, so its targets are valid by construction.

That removes a further 12-16% of CPython's overhead and about 9% of PostgreSQL select's.

### G2. Cross-module calls

**Translated GOT.** When the loader relocates a rewritten module, it fills a read-only array of pairs: each GOT
slot's resolved value and its translation. The PLT site then:
- loads the GOT slot and compares it with the recorded value;
- on a match, jumps through the translation;
- on a mismatch (the program rewrote its GOT, or lazy binding has not run), takes today's dispatcher path.

This needs BIND_NOW for rewritten modules, or a lazy-binding hook that writes the pair. The check stays exact.

**A cheaper dispatcher** for pointers into other modules (callbacks, cross-DSO vtables, vDSO calls):
- replace the binary search, seqlock retry and struct copy with a page-granular, read-only address-to-module table;
- write the hot path in assembly without the 7-register save.

The aim is the 1-3 ns the cache variant reaches.

### G3. Calls and returns

**Tuning the push routine does not pay.** Inlining it and removing its code read were both measured, and neither
moves the servers. The cost is the per-call-site machinery itself.

**Keeping transparency** (R on the program stack) means a stub per call site, because only the site knows `R'-R`.
What remains to tune is small:
- fewer stores per pair;
- stubs laid out next to their sites;
- one 16-byte `{R, R'}` entry instead of R and a twin R' in separate cache lines.

Expect a few percent.

**The structural option is a check-only shadow stack, as in CET, with the push in the callee.** Keep R' on the
program stack:
- a call becomes a plain `call f'`, with no stub;
- each function's entry pushes `(%rsp)` onto the shadow stack: once per function, not once per call site;
- each return compares the top entry with `(%rsp)`, pops it and runs a plain `ret`;
- there is no `R'-R`, no twin and no rewrite of the return slot, and a pair takes 2 taken branches, as in the
  original.

The entry sequence must spill, because IPA-RA callers may keep values in scratch registers. Hardware SHSTK, where
present, makes the push and the compare free. The `noss` variant bounds the gain from above.

The price is transparency: programs see translated return addresses. binCFI already emits translated FDEs and LSDAs,
so unwinding can follow. Code that reads return addresses breaks unless the loader maps R' back to R where addresses
leave the program's control flow (`dladdr`, `backtrace`):
- `backtrace()` with symbolization;
- `__builtin_return_address` comparisons;
- crash reporters.

This reverses M5b's principle of not changing what the program sees on its stack. It is a design decision, and the
only lever large enough for the databases.

### G4. Indirect-call checks

The CALL-table probe is a dependent chain: hash, slot load, compare, possibly more probes. MariaDB makes 18.5k
indirect calls per transaction, and its table does not stay in L1. Options:
- **A per-site hint:** the slot index of the last target, verified against the read-only table, so a corrupted
  hint only costs a full probe.
- **A lower load factor, or cache-line buckets,** to bound the probe chain.

### G5. Code size

- **Lookup-site markers:** every lookup site carries a 7-byte `nopl` marker. A side table keyed by the routine's
  return address gives the same violation report.
- **Removing per-call-site stubs** (G3) saves the most space. Shrinking stubs alone gained nothing measurable.

### G6. Kernel

- **Skip unchanged sigaction updates:** skip the begin/end update when a `sigaction` call changes nothing binCFI
  tracks. That saves two mprotects and a sigprocmask pair per call, and PostgreSQL backends make about 14 such
  calls each.
- **Otherwise,** the steady-state kernel extra follows the user-space footprint, so G1-G5 reduce it too.

## Caveats

- **No PMU in WSL2:** there are no cycle, cache-miss or branch-miss counts. Front-end and data stalls cannot be told
  apart directly.
- **Background load:** two unrelated CPU-bound processes ran on two E-cores throughout. Pairing variants within a
  round removes most of that noise. The min..max over rounds is in the data files.
- **Microbenchmark noise:** call cases vary by up to ±30% between sessions; the other cases repeat within 10%.
- **Instrument variants:** the ablation variants are not safe to deploy (see Setup and method).

## Reproduction

The scripts and raw data are in `~/bincfi-eval/ov` (RUNBOOK.md, section 10). Raw rounds are in
`ov/runs/campaign-{abl,abl2,ncr}.txt`; the split with min..max over rounds is in `ov/runs/split-final.md`. The
ablation patches are `ov/patches/*.py`; they apply to a copy of the m5d source, never to the binCFI repository.
