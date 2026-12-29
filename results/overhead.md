# binCFI m5d: where the overhead goes (nginx, Redis, MariaDB, PostgreSQL, CPython)

Snapshot: m5d = binCFI 2fe96d9 (merge of PR#9). PHP is out of scope. Nothing was changed in the binCFI repository:
the ablation variants are patched clones of my clone `v/m5d/src` (scripts in `ov/`, patches in `ov/patches/`).
Measured 2026-12-24 on an i7-13650HX under WSL2.

## Summary

**How much slower.** Server CPU per request (user time), m5d against the original. Throughput ratios are for
the server-bound tests.

| bench | throughput m5d/orig | user CPU m5d/orig | calls | returns | icall check | jumps | PLT + cross-module | rest | kernel extra (sys) |
|---|---|---|---|---|---|---|---|---|---|
| nginx small file | 0.65 | 2.3x | 15% | 10% | 7% | 32% | 27% | 9% | +1.3 µs/req (+20%) |
| nginx proxy | 0.64 | 2.3x | 19% | 11% | 9% | 26% | 22% | 13% | +2.1 µs/req |
| nginx regex location | 0.64 | 2.5x | 17% | 10% | 6% | 44% | 20% | 4% | +0.9 µs/req |
| nginx https | 0.44 | 3.2x | 24% | 12% | 4% | 14% | 38% | 8% | +3.5 µs/req |
| nginx gzip | 0.86 | 1.2x | 14% | 10% | 6% | 13% | 20% | 35% | +1.4 µs/req |
| redis LRANGE 0 99 | 0.37 | 3.8x | 32% | 23% | 2% | 16% | 26% | 0% | ~0 |
| redis MSET | 0.39 | 4.8x | 15% | 9% | 2% | 46% | 20% | 7% | ~0 |
| redis GET -P16 | 0.41 | 4.4x | 21% | 12% | 1% | 33% | 31% | 2% | ~0 |
| MariaDB point select | 0.63 | 2.0x | 39% | 17% | 18% | 4% | 13% | 9% | +5.1 µs/req |
| MariaDB read-only | 0.54 | 2.4x | 33% | 17% | 16% | 11% | 20% | 3% | +91 µs/txn (+22%) |
| MariaDB read-write | 0.61 | 2.1x | 35% | 17% | 16% | 7% | 19% | 6% | +71 µs/txn |
| PostgreSQL select | 0.59 | 2.0x | 41% | 17% | 9% | 12% | 9% | 13% | +2.8 µs/txn |
| PostgreSQL TPC-B | 0.65 | 1.9x | 43% | 16% | 8% | 15% | 13% | 5% | +8.6 µs/txn |
| CPython fib | 1/7.0 | 7.0x | 7% | 5% | 0% | **94%** | 0% | -5% | - |
| CPython re | 1/7.8 | 7.8x | 9% | 6% | 1% | **77%** | 1% | 6% | - |
| CPython json | 1/4.4 | 4.4x | 21% | 15% | 1% | 15% | **47%** | 0% | - |
| CPython sha256 | 1/4.1 | 4.1x | 24% | 15% | 3% | 34% | 38% | -14% | - |
| CPython composite | 1/4.8 | 4.8x | 17% | 11% | 2% | 35% | 29% | 6% | - |

The percentages are shares of the extra user CPU (m5d minus original); kernel time is shown apart. Section 5 has
every test and the method:

- **Calls and returns** are the shadow-stack pair. Its total is causal: the `noss` variant removes it. The
  split between calls and returns is by profile samples.
- **Jumps** are the indirect jumps (tail calls, jump tables, computed goto, unlabelled):
  - the misprediction of `ret $128`, which is causal (removed by `jfix`);
  - plus the lookup that remains after it, from profiles.
- **PLT + cross-module** covers calls into another module through ld.so's dispatcher:
  - the dispatcher's cost, which is causal (removed by `xfast`);
  - plus what remains behind a cache, from profiles.

  A PLT entry is a `jmp *GOT`. To count PLT among the jumps, add the two columns.
- **icall check** is the target lookup of an indirect call (from profiles). The call/return pair of that same
  indirect call is in the first two columns.
- **Rest** is the remainder: code growth (i-cache, iTLB, BTB), table misses, skid, interactions and noise.

**What the numbers say**

1. **The answer to "calls, jumps or returns" depends on the program.**
   - **MariaDB and PostgreSQL:** calls and returns are 50-60% of the overhead.
   - **CPython:** jumps dominate. The interpreter's computed-goto dispatch is a checked jump-table jump, and every
     one ends in an always-mispredicted `ret $128`.
   - **nginx and Redis:** jumps and cross-module calls are each 20-45%.
2. **Calls cost about twice what returns cost** (about 2:1 by profile samples, 19:16 by instruction count). They
   cannot be separated causally: a return pops what its call pushed.
3. **A call/return pair costs far more in situ than in a loop:** 7-10 ns in MariaDB and PostgreSQL, against 1.8-2.9
   ns in a tight loop and 3-5 ns in CPython and Redis. No single instruction is to blame:
   - The push routine's hottest point sits right after it reads `R'-R` from the stub's own code bytes. Variant
     `ncr` removes that read: samples leave the routine, but CPU per request does not change (-4% to +3%).
   - Neither inlining (`inl`) nor removing the code read (`ncr`) helps the servers. Only removing the per-call-site
     stub machinery (`noss`) does.
   - The cost is the machinery as a whole in a big binary: 143,783 out-of-line stubs in postgres, five extra
     taken branches and 13 extra stores (spills, shadow and twin writes, return-slot rewrites) per call/return
     pair. That is front-end and footprint pressure, which a loop hides.

   Section 6 has the details.
4. **`ret $128` costs 10-14 ns per jump** in situ, and ld.so's dispatcher **8-17 ns per cross-module call**.
   Both match the loop measurements: these costs are per event, not caused by cache pressure.
5. **Kernel:** a request makes no more system calls, context switches or page faults than in the original.
   - **Steady state:** kernel time still rises 10-22%, and disappears with the user-space overhead
     (`fwdopt`): it is cache and TLB pressure from the larger user footprint.
   - **PostgreSQL connections:** kernel time rises 52% (+880 µs each). Forking the bigger image takes 11% more
     page faults, plus the sigaction hook's mprotect/sigprocmask pairs.

**Biggest levers, measured by ablation** (share of the overhead removed):

| change | nginx | Redis (server-bound) | MariaDB | PostgreSQL | CPython |
|---|---|---|---|---|---|
| jumps: per-site `jmp *` instead of `ret $128` (`jfix`) | 10-32% | 13-40% | 0-7% | 3-5% | 12-78% (fib 78, re 65) |
| cross-module: cache in front of the dispatcher (`xfast`) | 14-28% | 17-25% | 9-16% | 5-9% | 0-39% (json 39) |
| no shadow stack at all (`noss`; the upper bound for any call/return redesign) | 24-35% | 24-55% | 50-56% | 57-58% | 13-40% |
| jfix + inline push/check + xfast (`best`) | 30-66% | 74-79% | 15-33% | 17-21% | 68-80% |
| noss + jfix + xfast (`fwdopt`; no backward-edge protection) | 52-80% | 89-93% | 69-71% | 76-79% | 84-90% |
| stub passes `R'-R` on the stack, no code read (`ncr`) | -5 to +2% | -1 to +12% | -4 to +3% | -1 to +3% | -2 to +5% |

What `best` leaves shows the order of work:
- **CPython, Redis, nginx:** fix the jumps and the cross-module path first; that alone removes most of the
  overhead.
- **MariaDB, PostgreSQL:** the shadow-stack call/return pair is the bulk, and only a cheaper call/return design
  moves them.

Section 8 has the guidance.

## 1. How it was measured

**Machine.** i7-13650HX (6 P + 8 E cores, 20 threads), WSL2 (Hyper-V). There is no hardware PMU inside WSL2, so
there are no cycle, instruction or branch-miss counts. Profiles use the `cpu-clock` software event, user space only
(`perf_event_paranoid=2`).

**Workloads.** The `lib/perf.sh` configurations, with pinning (`ov/bench.sh`):

| bench | load |
|---|---|
| nginx | 4 workers (cores 0-3), wrk -t4 -c64 (8-13): small file, index, proxy, regex location, https, gzip |
| redis | server on core 0, redis-benchmark -c50 on 8-11: SET, GET, INCR, LPUSH (1M each), LRANGE 0 99, MSET, GET -P16 |
| mdb | MariaDB on 0-5, sysbench 16 threads (8-15): point select, oltp_read_only, oltp_read_write |
| pg | PostgreSQL 16 on 0-5, pgbench -c16 (8-15): -S select, TPC-B (synchronous_commit=off), -C connect |
| py | python3.12 on core 3: the perf.sh composite, fib(32), json dumps/loads, re.findall, sha256 |

**Metric.** Server CPU per request (user and sys, microseconds), from the utime/stime of every server process and
its descendants over the load window (`ov/sesscpu.py`, `ov/sessprocs.py`; PostgreSQL's children call `setsid()`).
This is the cost that instrumentation adds, whether the client or the server limits throughput. For Python: CPU
seconds per run.

The non-pipelined Redis SET/GET/INCR/LPUSH runs are limited by the single-threaded client:
- their throughput ratio says nothing;
- their extra CPU is under 1.2 µs per request and noisy;
- the summary therefore uses LRANGE, MSET and GET -P16.

**Rounds.** Variants run interleaved, every difference is taken within a round (paired), and the median over
rounds is reported:
- campaign `abl`: 8 variants × 3 rounds over all benchmarks;
- campaign `abl2`: 7 variants × 5 rounds over nginx and Redis, which replaces `abl` for those two.
- campaign `ncr`: orig, m5d, ncr and noss × 3 rounds over all benchmarks (section 6).

Another session's two `php.cfi` processes ran at 100% on two E-cores throughout. Pairing removes most of that
noise; the min..max over rounds is in `ov/runs/split-final.md`.

**Three independent methods**, combined:

1. **Ablations (causal, in situ).** Variants of m5d, each removing one mechanism (`ov/patches/*.py`, built with
   `ov/mkvariant.sh`). Every timed variant passes `ov/validate.sh`:
   - response bodies and Redis values;
   - sysbench and pgbench without errors;
   - PostgreSQL error recovery;
   - Python results equal to the original's.

   | variant | change against m5d | what the difference measures |
   |---|---|---|
   | `noss` | direct call = plain `call f'`, return = plain `ret`; indirect calls keep the target check | the shadow-stack call/return mechanism (stub, push, return check and translation) and its code size |
   | `jfix` | jump routines end with `ret` to the site, which does `jmp *` itself, instead of `ret $128` | the misprediction of `ret $128` on every tail/jtab/ij jump |
   | `xfast` | a 1024-entry translation cache probed before the ld.so dispatcher | the ld.so cross-module dispatcher (`find_mod` + `mtt_lookup` + register saves) |
   | `inl` | shadow-stack push and return check inline instead of calls to `__bincfi_ss_push`/`__bincfi_ret` | two call/ret pairs and one load per call+return, against more code |
   | `ncr` | the stub passes `R'-R` on the stack (`pushq $imm`) instead of the push routine reading it from the stub's code | the data read of a code line in every call (section 6) |
   | `best` | jfix + inl + xfast | what remains with full protection and these fixes |
   | `fwdopt` | noss + jfix + xfast | what remains without backward-edge protection |

   These variants are measuring instruments, not proposals:
   - `noss` has no backward-edge protection.
   - `jfix` has a one-instruction signal window: the target sits below the signal-safe zone.
   - `xfast`'s cache is writable by the process.
   - Under `noss`, Redis's crash-report test (watchdog `backtrace()`) aborts. The same test already failed under
     earlier snapshots (findings.md), and none of the loads unwinds.
2. **Event counts.** A counting variant (`cnt`) increments one counter per routine entry: calls, returns, icalls,
   PLT, tail/jtab/ij jumps, dispatcher calls and extra hash probes. The counters are read from the live processes
   (`ov/cnt.py`, `ov/cntd.py`). Counts per request multiplied by per-event costs from microbenchmarks
   (`ov/micro/mb.c`) give a **count model**: what the overhead would be if every event cost what it costs in a
   tight loop.
3. **Profiles.** Every address of every rewritten module is labelled:
   - `ov/listing.py` regenerates the module's assembly with binCFI's own emitter and reassembles it with local
     labels; all modules come out byte-identical to the store copies.
   - `ov/classify.py` then buckets the samples into original code, call stubs, shadow-stack push, return check,
     icall, PLT, ld.so dispatcher and jumps.

   With `cpu-clock`, a stall is charged to the instruction *after* it (skid). A mispredicted `ret $128` is
   therefore charged to the jump target in original code, so instrumentation buckets are lower bounds. This was
   confirmed: `jfix` cut the "app" samples of fib from 1610 to 449.

## 2. Mechanisms and their cost per event

The m5d instrumentation, per branch kind (from `rewrite/emit.py`, `runtime/lookup.s`, `runtime/ldso/rt.[cs]`):

| branch | m5d translation | extra work per event |
|---|---|---|
| direct call | `call .Lk_S` → stub: `call __bincfi_ss_push`; `subq $(R'-R),(%rsp)`; `jmp f'` | 1 call/ret pair, ~19 instructions, 7 loads (one reads the stub's own code bytes as data: the `subq` immediate), 6 stores, one RMW of the return slot |
| return | `call __bincfi_ret; nopl; ret` | 1 call/ret pair, ~16 instructions, 6 loads (R' from the twin region, a separate cache line), 4 stores; the final `ret` goes to R' and is predicted by the RSB |
| indirect call | stub as above, then `pushq OP; call __bincfi_icall; ...; jmp *-8(%rsp)` | + MTT hash lookup (multiplicative hash, linear probing, 8-byte entries) |
| PLT call | `pushq OP; call __bincfi_plt; ...; jmp *-8(%rsp)` | own-module range check fails, then `BINCFI_OTHER`: an indirect call into the ld.so dispatcher (7 register pushes, `rt_dispatch`: seqlock read, binary search over up to 161 modules, 64-byte `struct mod` copy, target module's MTT probe) |
| tail / jtab / ij jump | `lea -128(%rsp),%rsp; pushq OP; call __bincfi_X` | flags save (`lahf`/`seto`), MTT lookup, then `ret $128` to the translation: **always mispredicted** (the RSB predicts the call site) |

**Cost per event in a tight loop** (`ov/micro`, core 3, 30M iterations; every variant in one session, `r3-*.txt`):

| case (ns per iteration) | orig | m5d | jfix | noss | inl | xfast | best | fwdopt | ncr |
|---|---|---|---|---|---|---|---|---|---|
| call-direct | 0.67 | 2.22 | 2.33 | 0.44 | 2.32 | 2.22 | 1.86 | 0.45 | 2.62 |
| call-depth2 | 0.87 | 5.65 | 4.67 | 0.66 | 4.14 | 6.50 | 3.80 | 0.67 | 4.76 |
| call-indirect | 0.85 | 3.28 | 3.58 | 2.69 | 2.74 | 3.48 | 2.61 | 2.14 | 3.38 |
| call-plt | 0.50 | 14.63 | 15.35 | 13.38 | 12.50 | 3.36 | 2.88 | 1.52 | 14.19 |
| call-xmod-ptr | 1.32 | 15.16 | 16.59 | 12.27 | 11.42 | 3.25 | 3.92 | 3.41 | 13.90 |
| libc-strlen (PLT) | 0.90 | 15.57 | 15.45 | 12.09 | 14.05 | 4.23 | 3.61 | 2.80 | 15.13 |
| switch-seq | 1.55 | 14.87 | 5.79 | 12.21 | 12.55 | 15.00 | 4.37 | 3.22 | 15.01 |
| switch-rnd | 8.00 | 16.11 | 15.44 | 13.67 | 14.76 | 16.45 | 12.56 | 12.42 | 15.95 |
| tailcall-ptr | 0.60 | 14.20 | 3.50 | 10.60 | 12.45 | 13.95 | 3.08 | 2.26 | 13.65 |
| goto-seq | 0.23 | 11.01 | 3.04 | 11.23 | 11.28 | 11.46 | 2.67 | 2.49 | 11.28 |
| goto-rnd | 0.59 | 11.48 | 2.78 | 11.44 | 11.33 | 12.00 | 2.80 | 2.89 | 12.05 |

How to read the loop numbers:
- **Noise:** the call cases vary by up to ±30% between sessions (an earlier session gave call-direct 3.34 for m5d
  and 0.44 for orig). The other cases repeat within 10%.
- **`jfix`:** it helps only predictable jumps. With random targets (switch-rnd) the per-site jump mispredicts as
  the original does, and only the routine's own cost stays.
- **`ncr`:** in a loop the stub's code line is always in L1d, so `ncr` cannot win here; its test is in situ
  (section 6).

**Cost per event in situ.** Each ablation's saving divided by the event count per request (`ov/cnt.py`):

| bench | ns per call/return pair (`noss`) | ns per jump, `ret $128` part (`jfix`) | ns per cross-module call, dispatcher part (`xfast`) |
|---|---|---|---|
| nginx small / proxy / regex / https | 3.8 / 4.5 / 4.7 / 5.6 | 13.3 / 9.8 / 13.6 / 13.8 | 15.8 / 13.8 / 12.0 / 12.9 |
| redis LRANGE / MSET / GET -P16 | 3.5 / 3.5 / 3.8 | 12.9 / 11.0 / 13.4 | 8.5 / 7.4 / 8.8 |
| MariaDB point / ro / rw | 10.0 / 7.4 / 8.0 | (too few jumps) / 10.5 / 4.3 | 16.8 / 17.2 / 15.0 |
| PostgreSQL select / TPC-B | 8.3 / 9.7 | 3.2 / 5.3 | 7.6 / 16.9 |
| CPython composite / fib / json / re / sha | 3.3 / 4.6 / 3.8 / 3.0 / 4.6 | 10.5 / 10.4 / 7.7 / 10.5 / 20.5 | 9.2 / - / 10.5 / - / 10.8 |
| tight loop (micro, m5d - variant; two sessions) | 1.8-2.9 | 8-11 | 11-13 |

Jumps and cross-module calls cost what they cost in a loop. A call/return pair costs about what it costs in a loop
in CPython and Redis, but 3-5× that in MariaDB and PostgreSQL (section 6).

## 3. Event counts and the count model

Events per request (`cnt` variant; CPython: per run). `x.plt` and `x.icall` are the PLT calls and the indirect calls
whose target is in another module, i.e. the ones that go to ld.so's dispatcher.

| bench | calls (= returns) | icalls | x.plt | x.icall | jtab | tail | ij |
|---|---|---|---|---|---|---|---|
| nginx small | 259 | 73 | 51 | 0.1 | 44 | 25 | 0 |
| nginx proxy | 583 | 168 | 105 | 0.2 | 81 | 65 | 0 |
| nginx regex | 202 | 52 | 43 | 0.1 | 58 | 25 | 0 |
| nginx https | 802 | 124 | 279 | 0.1 | 61 | 34 | 0 |
| nginx gzip | 657 | 89 | 73 | 10 | 46 | 29 | 0 |
| redis GET | 105 | 9.5 | 32 | 0.2 | 24 | 0 | 0 |
| redis LRANGE 0 99 | 2,043 | 109 | 352 | 0.1 | 131 | 0 | 0 |
| redis MSET | 530 | 96 | 171 | 0.1 | 262 | 10 | 0 |
| redis GET -P16 | 81 | 6.4 | 27 | 0 | 20 | 0 | 0 |
| MariaDB point | 1,253 | 353 | 122 | 5 | 33 | 55 | 0 |
| MariaDB ro (per txn) | 51,130 | 18,554 | 6,992 | 81 | 2,484 | 2,856 | 0 |
| MariaDB rw (per txn) | 55,784 | 18,354 | 8,738 | 94 | 2,580 | 2,859 | 0 |
| PostgreSQL select | 2,197 | 582 | 164 | 25 | 248 | 25 | 0 |
| PostgreSQL TPC-B | 13,478 | 3,092 | 1,036 | 137 | 1,981 | 174 | 156 |
| CPython fib | 26.2M | 0.2M | 0.1M | 0 | 70.8M | 0.1M | 0 |
| CPython json | 92.8M | 9.3M | 35.1M | 1.2M | 1.7M | 13.9M | 0 |
| CPython re | 93.5M | 6.1M | 4.1M | 0 | 109.5M | 4.1M | 0 |
| CPython sha256 | 88.5M | 8.6M | 24.7M | 3.0M | 9.9M | 4.3M | 0 |

CPython's computed-goto dispatch is classified as jump-table jumps: one per bytecode in fib and re.

**Count model / measured extra user CPU.** The count model multiplies these counts by the per-event costs from
the microbenchmark:

| bench family | model / measured | where the model's share goes |
|---|---|---|
| Redis | 0.8-1.2 | the per-event costs explain everything |
| CPython | 0.8-1.1 | the per-event costs explain everything |
| nginx | 0.2-0.4 | about 60% is in-situ cost the loop does not show |
| MariaDB | 0.3-0.4 | about 60% is in-situ cost the loop does not show |
| PostgreSQL | 0.4 | about 60% is in-situ cost the loop does not show |

The in-situ cost is mostly the call/return pair (section 2) and code growth. The rewritten code is 1.6-2.2× the
original `.text`:

| module | code growth (m5d) |
|---|---|
| nginx | 1.58× |
| libc | 1.64× |
| libcrypto | 1.66× |
| mariadbd | 1.87× |
| libstdc++ | 1.89× |
| postgres | 2.15× |
| libssl | 2.17× |
| python3.12 | 1.82× |

## 4. Ablations

Share of the extra user CPU (m5d - original) that each variant removes, paired by round:

| bench | extra | jfix | noss | xfast | best | fwdopt |
|---|---|---|---|---|---|---|
| nginx small | 3.9 µs | 23% | 25% | 21% | 58% | 79% |
| nginx index | 3.7 µs | 18% | 26% | 15% | 48% | 70% |
| nginx proxy | 8.6 µs | 17% | 31% | 17% | 52% | 76% |
| nginx regex | 3.5 µs | 32% | 27% | 15% | 66% | 80% |
| nginx https | 12.7 µs | 10% | 35% | 28% | 60% | 77% |
| nginx gzip | 7.1 µs | 6% | 24% | 14% | 30% | 52% |
| redis LRANGE 0 99 | 12.8 µs | 13% | 55% | 23% | 76% | 93% |
| redis MSET | 7.5 µs | 40% | 24% | 17% | 79% | 90% |
| redis GET -P16 | 0.94 µs | 28% | 33% | 25% | 74% | 89% |
| MariaDB point | 22 µs | 0% | 56% | 9% | 15% | 69% |
| MariaDB ro | 754 µs | 7% | 50% | 16% | 33% | 71% |
| MariaDB rw | 867 µs | 3% | 52% | 15% | 29% | 71% |
| PostgreSQL select | 32 µs | 3% | 57% | 5% | 17% | 76% |
| PostgreSQL TPC-B | 224 µs | 5% | 58% | 9% | 21% | 79% |
| PostgreSQL connect | 532 µs | 5% | 48% | 27% | 46% | 82% |
| CPython composite | 0.87 s | 29% | 28% | 23% | 78% | 90% |
| CPython fib | 0.95 s | 78% | 13% | -1% | 80% | 86% |
| CPython json | 0.97 s | 12% | 36% | 39% | 76% | 85% |
| CPython re | 1.83 s | 65% | 15% | 0% | 80% | 85% |
| CPython sha256 | 1.03 s | 28% | 40% | 29% | 68% | 84% |

**`inl`.** Inlining the push and the return check (`inl`) cuts the loop cost of a pair (3.3 → 2.1 ns in one session,
about equal in another) but saves nothing in MariaDB or PostgreSQL (-1% to +10%). The code grows 2.5-3.3× instead of
1.6-2.2×. This agrees with binCFI's own M5c measurement (design.md: the inline push was dropped for its size).

**Interactions.** In nginx, MariaDB and PostgreSQL, removing the three mechanisms together (`fwdopt`) saves 10-25%
more than the three single savings added up. The shared cost is code footprint: removing one mechanism while the
other two still bloat the code recovers little of it.

## 5. The split per benchmark

Method, per benchmark, all in user CPU (`ov/split.py`):

| column | how it is computed |
|---|---|
| calls / returns | (m5d - noss), split in the ratio of the m5d profile's call.* and ret.* samples |
| icall check | m5d user × share of icall.* samples (lower bound) |
| jumps | (m5d - jfix) + best user × share of jmp.* samples in best (the lookup that remains) |
| PLT + cross-module | (m5d - xfast) + best user × share of plt.* and xmod samples in best |
| rest | the extra minus the five columns |
| kernel | m5d - original sys time |

The full table, with the min..max of every causal delta over rounds, is `ov/runs/split-final.md`. The summary table
above shows the server-bound tests.

Two exceptions, where the user-time split is not the main story:
- **PostgreSQL connect:** the cost is mostly kernel time (+882 µs sys per connection against +532 µs user).
- **Redis SET/GET/INCR/LPUSH:** the extra is under 1.2 µs per request, split about 25% calls+returns, 30% jumps,
  30% cross-module.

## 6. Calls against returns, and inside the routines

**Why the split cannot be causal.** The return checks the entry its call pushed, and the program's stack holds the
original return address R, which only the shadow stack's twin entry translates to R'. Removing the push alone
leaves returns that cannot find R'; removing the check alone still needs the translation. `noss` removes both. The
ratio comes from two sources, which agree:

- **profile samples:** in MariaDB and PostgreSQL, call.* outweighs ret.* by 2.0-2.8×;
- **static work:** about 19 instructions / 7 loads / 6 stores on the call side against 16 / 6 / 4 on the return
  side, plus the stub's extra `call`, `jmp` and RMW.

**Where the routines stall** (`ov/ssins.py`: samples per instruction in the m5d profiles; a sample lands on the
instruction after the stall):

| bench | `__bincfi_ss_push`: share on `sub %rdx,%rcx` (after `movslq 4(%rdx),%rdx`, the read of the stub's code bytes) | `__bincfi_ret`: share after the shadow-entry compare / after the twin load |
|---|---|---|
| PostgreSQL select | 32% | 20% / 18% |
| MariaDB ro | 26% | 22% / 15% |
| nginx small | 34% | 23% / 22% |
| redis LRANGE (one hot loop, few call sites) | 15% | 16% / 21% |

In big binaries with many distinct call sites, a third of the push routine's samples sit right after the read of
`R'-R` from the stub, a data access to a code line. Where the same few sites repeat (redis LRANGE), that share
halves. That made the read a suspect: an L1d miss, plus a dTLB entry for a code page, at every distinct call site.

**Test: variant `ncr`.** It removes the read:
- the stub passes `R'-R` with `pushq $imm`, and the push routine writes R into the return slot itself and ends
  with `ret $8` (`ov/patches/ncr.py`);
- all 143,783 stubs in postgres have the new form, and `ncr` passes `ov/validate.sh`.

Campaign `ncr`: 3 paired rounds with orig, m5d and noss, all benchmarks.

| bench | extra (m5d - orig) | shadow-stack pair (m5d - noss) | m5d - ncr, median [min..max] | share of extra |
|---|---|---|---|---|
| nginx small | 3.95 µs | 1.30 | -0.19 [-0.24..0.22] | -5% |
| nginx https | 11.8 µs | 4.07 | -0.43 [-0.86..-0.09] | -4% |
| redis LRANGE 0 99 | 12.6 µs | 6.60 | -0.18 [-0.67..0.58] | -1% |
| redis MSET | 7.5 µs | 1.19 | 0.88 [-0.09..0.99] | 12% |
| MariaDB point | 22.2 µs | 12.1 | 0.64 [0.60..2.21] | 3% |
| MariaDB ro | 759 µs | 358 | -1.6 [-39..33] | 0% |
| MariaDB rw | 875 µs | 429 | -32 [-59..-3] | -4% |
| PostgreSQL select | 30.9 µs | 16.9 | -0.19 [-0.41..-0.04] | -1% |
| PostgreSQL TPC-B | 227 µs | 124 | 7.1 [1.5..18] | 3% |
| CPython composite / json / sha | 0.86 / 0.99 / 1.01 s | 0.27 / 0.33 / 0.34 | 0.01 / -0.01 / 0.05 | 1% / -1% / 5% |

**Result: no gain.** In the PostgreSQL select profile of `ncr`:
- the push routine falls from 14.5% to 9.1% of postgres's samples, and the stubs rise from 3.9% to 6.1%;
- call machinery as a whole falls from 18.4% to 15.2%;
- yet CPU per request is unchanged.

The stall moved; that load was not its cause. With `cpu-clock` sampling, a hot instruction marks where retirement
waited, not what it waited for. Without a PMU this per-instruction picture cannot separate front-end stalls from
data stalls. The same caution applies to the return routine's twin load.

**What the evidence leaves.**
- **Size, not instructions:** the cost of a pair grows with the program, not with the push routine's
  instructions. It is 3-5 ns in CPython's and Redis's hot loops and 7-10 ns in PostgreSQL and MariaDB.
- **Every routine-level change failed:** `inl` (no routine calls, 2.5-3.3× code) and `ncr` (no code read, smaller
  stubs) both leave it. Only `noss` (no stub, no push, smaller code) removes it.
- **The likely culprit is the per-call-site machinery as a whole,** in a binary whose branch and code working set
  already strains the front end. A call/return pair runs:

  | path | taken branches |
  |---|---|
  | site → stub → push routine → stub → callee | 4 |
  | return site → return routine → site → R' | 3 |

  That is 7 taken branches where the original has 2, through an out-of-line stub for each of 143,783 call sites,
  with 13 extra stores. Those are front-end (i-cache, uop cache, BTB) and footprint costs that a loop hides.

## 7. Kernel side

From `/proc` counters taken around each load window (`ov/sessk.py`, `KSTAT=1`; last round of `abl`):

| bench | sys µs per request, orig → m5d | syscalls, context switches, faults per request |
|---|---|---|
| nginx small | 6.95 → 8.35 (+20%) | identical (1 read, 3 writes, no faults) |
| nginx https | 6.68 → 10.15 (+52%) | identical |
| MariaDB ro | 427 → 519 (+22%) | identical syscalls; involuntary switches 3.12 → 3.36 per txn |
| PostgreSQL TPC-B | 160 → 174 (+9%) | minor faults 0.75 → 1.14 per txn |
| PostgreSQL connect | 1,688 → 2,570 (+52%) | minor faults 889 → 983 per connection (+11%); `best`, with 2.5-3.3× code: 1,117 faults, 2,957 µs |

**Steady state.** binCFI makes the kernel do no extra work per request. The extra kernel time scales with the
user-space overhead and is gone in `fwdopt` (nginx small: 7.75 µs, orig 8.26). It is the kernel running on caches
and TLBs that the larger user code and its tables have displaced.

**Fork-heavy servers.** PostgreSQL forks a backend per connection, and the kernel cost grows with:
- the size of the image: page tables, and faults on rewritten code pages;
- the sigaction hook's state updates, about 24 extra mprotect and 24 rt_sigprocmask calls per connection (strace,
  earlier session).

## 8. Guidance

Ordered by expected gain. Each item says what the measurements support and how far.

### G1. Indirect jumps: stop mispredicting them (CPython up to 78%, nginx/Redis 10-40%)

**Per-site jump instead of `ret $128`.** `jfix` keeps the check and the table lookup. The routine returns to its
site, where the RSB predicts it, and the site jumps through its own `jmp *`, which the indirect predictor handles
per site like the original jump. That saves 10.4 ns per jump in fib and 13 ns in nginx.

The `jfix` measuring version has a one-instruction window: after the site restores `%rsp`, the translated target
lies below the signal-safe zone. To close it:
- the routine writes the translation into a per-thread slot in the `%gs` header page;
- the site does `jmp *%gs:SLOT`;
- binCFI's signal trampoline (rt.c owns every signal frame) saves and restores the slot around handlers, as it
  already does for SSP.

This adds no new class of exposure. m5d's icall and PLT paths already jump through a translated target held in
writable stack memory (`jmp *-8(%rsp)`).

**Translate jump tables statically.** This is binCFI's own "phase B". After `jfix`, the lookup is still the largest
instrumentation bucket in CPython: jmp.lookup is 31-33% of `best`'s samples in fib and re. Where the analysis has
bounded a table (the compiler's bounds check, or a `movzbl` index into a 256-entry computed-goto table), do this:
- emit a read-only translated copy of the table;
- jump through it with the original bounds check, so the targets are valid by construction;
- keep everything else on the checked path.

This removes the remaining 0.15 s of fib's extra (16%) and 0.22 s of re's (12%), and about 9% of PostgreSQL
select's extra.

### G2. Cross-module calls: resolve PLT targets at load time (nginx 14-28%, Redis 17-25%, CPython json 39%, MariaDB 15%)

Every PLT call takes the full dispatcher path today (section 2), 8-17 ns per call. `xfast`'s cache shows what a fast
path is worth; a production version needs no writable cache:

- **Translated GOT.** When the binCFI loader relocates a rewritten module, it fills a read-only array next to the
  GOT. Each entry is `{the value the GOT slot was resolved to, its translation}`, computed once by the existing
  dispatcher logic. The PLT site becomes:
  - load `GOT[i]`, compare it with the recorded value, then `jmp *xlat[i]`;
  - on a mismatch (the program rewrote its GOT, or lazy binding has not run yet), take today's dispatcher path.

  This needs BIND_NOW for rewritten modules, or a hook in the lazy fixup that writes the pair too. The check stays
  exact: the target is the one the loader resolved and checked.
- **A cheaper dispatcher** for what remains: pointers into other modules (callbacks, vtables across DSOs), and the
  vDSO calls behind Redis's 7-11% of clock_gettime time.
  - Replace the binary search over up to 161 modules, the seqlock retry and the 64-byte struct copy with a
    page-granular address → module table (two-level, read-only, rebuilt by the loader under its existing update
    lock).
  - Write the hot path in assembly without the 7-register save.

  The aim is the 1-3 ns `xfast` shows.

### G3. Calls and returns: make the pair cheaper where programs are big (MariaDB/PostgreSQL 50-58%)

Section 6 says what not to expect. Tuning the push routine does not pay: inlining it (`inl`) and removing its
read of the stub (`ncr`) were both measured, and neither moves the servers. The pair's cost is the per-call-site
machinery itself: an out-of-line stub per call site, 7 taken branches per pair instead of 2, and 13 extra stores.
It costs most in big binaries. Two directions follow.

- **Keep transparency (R on the program stack), and accept that the pair stays expensive.** A stub per call site
  is then unavoidable: only the site knows `R'-R`. What is left is small:
  - fewer stores per pair;
  - stubs laid out next to their sites;
  - one 16-byte `{R, R'}` entry instead of R and a twin R' in separate lines.

  Expect a few percent, not tens. The routine-level evidence for any of these is weak (section 6).
- **The structural option: a check-only shadow stack, as in CET, with the push in the callee.** Keep R' on the
  program stack:
  - a call becomes a plain `call f'`, with no stub;
  - each function's entry pushes its own return address, `(%rsp)`, onto the shadow stack. That is once per
    function, not once per call site: postgres has 143,783 call sites;
  - each return compares the top entry with `(%rsp)`, pops it and runs a plain `ret`;
  - no `R'-R`, no twin, no rewrite of the return slot;
  - 2 taken branches per pair, as in the original.

  `noss` bounds the gain from above: 50-58% of MariaDB's and PostgreSQL's overhead and 24-55% of nginx's and
  Redis's, minus the push and the compare. Compiler shadow stacks of this shape (prologue push, epilogue check) are
  reported in the literature at a few percent. Hardware SHSTK, where present, makes the push and the compare free
  (D8 in design.md). The push must not need a free register: IPA-RA callers may keep values in `%r11` across calls
  to local functions, so the entry sequence spills, as the push routine does now.

  The price is transparency: programs see translated return addresses. binCFI already emits translated FDEs and
  LSDAs for its code, so the unwinder can follow. What breaks is code that reads return addresses:
  - `backtrace()` with symbolization;
  - `__builtin_return_address` comparisons;
  - Redis's crash report, which aborts under `noss`.

  These would need the loader to translate R' back to R where the address leaves the program's control flow
  (`dladdr`, `backtrace`). This reverses M5b's principle ("without changing what the program sees on its stack"),
  so it is a design decision, not a tuning step. It is also the only lever large enough for the databases.

### G4. Indirect-call checks (MariaDB 16-18%, PostgreSQL 8-9%)

The CALL-table probe is a dependent chain: hash, slot load, compare, possibly several probes. In MariaDB, with
18.5k indirect calls per transaction, the table does not stay in L1. The options below are not measured:

- **A per-site hint:** the slot index of the last target, kept in a per-thread or per-site array. It is verified
  against the read-only MTT (`mtt[hint].key == target`), so a poisoned hint only costs a full probe and never
  passes a wrong target.
- **A lower load factor, or a cache-line-bucketed table** for the CALL class, to bound the probe chain.

### G5. Code size (rest column: 3-14% in the servers, 35% in nginx gzip)

- **`nopl site` markers:** every lookup site carries a 7-byte marker. A side table keyed by the routine's return
  address gives the same report.
- **Smaller stubs:** `ncr`'s stubs are 12-15 bytes instead of 18, which alone gained nothing measurable.
  Removing the stubs (G3) is what saves the space.
- **Fork-heavy servers** pay code size again as page-fault and page-table cost per fork (section 7).

### G6. Kernel

- **Skip unchanged sigaction updates.** Skip `begin_update`/`end_update` (two mprotects and a sigprocmask pair)
  when a `sigaction` call changes nothing binCFI tracks. PostgreSQL backends make about 14 such calls each.
- **Otherwise,** the steady-state kernel extra follows the user-space footprint (section 7): G1-G5 reduce it too.

## 9. Files and reproduction

See RUNBOOK.md section 10. Data:

| path | content |
|---|---|
| `ov/runs/campaign-abl.txt`, `campaign-abl2.txt` | raw rounds (all variants; abl2: nginx and Redis, 5 rounds) |
| `ov/runs/campaign-ncr.txt`, `ov/runs/ncr/pg-*.data` | the `ncr` test and its PostgreSQL profile |
| `ov/runs/split-final.md` | the split and the paired deltas with min..max |
| `ov/runs/model-abl.txt`, `summ-abl.txt` | count model; throughput and kernel events |
| `ov/runs/cnt-*.log`, `ov/runs/cnt/` | event counts |
| `ov/runs/prof-{orig,m5d,best}.json` | bucketed profiles |
| `ov/micro/r*-<variant>.txt` | microbenchmarks |
| `ov/patches/*.py` | the ablation patches |
