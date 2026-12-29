# binCFI on modern cloud software: an independent robustness evaluation

**Versions under test:**

- Main investigation: binCFI snapshot `4c74ccc` ("M5e part 1").
- Every failure was re-checked on the tip, `8a9fd75` ("Release 0.2.0"). The current `main`, `decf00d`, has the same tree.
- The binCFI repository was only read, never written. All work is in `~/bincfi-eval`.

**Where the evidence is:**

- Repro scripts and per-case analyses: `~/bincfi-eval/repros/CATALOG.md`.
- Running log: `~/bincfi-eval/results/findings.md`.
- Performance scripts and raw numbers: `~/bincfi-eval/perf/`.

## 1. Bottom line

| Software class | Verdict | Why |
|---|---|---|
| Classic native C servers: nginx, Apache httpd + PHP-FPM, Redis, memcached, MariaDB, PostgreSQL | **Works**, after some configuration changes | Official test suites are identical to the original's (one Redis test differs: a crash backtrace). PostgreSQL needs `jit=off`; the default `jit=on` turns one query into a whole-cluster crash restart (C02). |
| HAProxy | **Works only without regexes** | PCRE2 JIT is denied, and HAProxy treats that as a fatal config error (C03). |
| PHP (CLI, FPM) | **Works, slowly and noisily** | PCRE JIT falls back with a warning in every process (C04). Enabling opcache JIT aborts (C05). CPU-bound PHP code is **10.9× slower**. |
| Python (web stack: FastAPI, uvicorn, pydantic-core, orjson, cryptography) | **Works**, with three serious exceptions | numpy cannot be rewritten, so the data/ML stack is out (C15). Asynchronous signals with faulthandler on cause a false CFI abort in about half of launches (**C18, new**). `-X perf` is fatal (C19). CPU-bound Python is **4.6× slower**. |
| Varnish | **Does not run** | VCL is compiled to a `.so` at run time (C14). |
| Node.js (V8), OpenJDK | **Do not run**, even with `--jitless` / `-Xint` | Runtime code generation (C07, C08). With `--jitless`, V8's computed builtin entries are false violations (C07). |
| Go (etcd, containerd, any program that links `crypto/*`) | **Do not run** | A false CFI violation at start-up in every binary tested (C09). The rewriter needs more than 12.7 GB for containerd (C10). |
| Rust (ripgrep, fd) | **Works** | Identical output on a 14-check battery. Rust binaries carry `.eh_frame`, so Go's anchor problem does not arise. `-P` falls back to the PCRE2 interpreter with a stderr line. Only CLI programs were tested, plus Rust extension modules inside Python. |

**Robustness verdict:** binCFI is robust for **traditional, ahead-of-time compiled C/C++ daemons with glibc and no runtime code generation**, and that covers a meaningful slice of cloud infrastructure. It is **not robust for most of the modern cloud stack**: JIT runtimes, Go, numerical Python, run-time-compiled plugins, profilers and APM agents, and processes that rebuild their environment. Its failure mode in deny mode is process death (exit 127 or SIGABRT), sometimes of a whole service tree (PostgreSQL), sometimes in only half of all launches (C18).

## 2. Method

**Environment:**

- Host: WSL2, Ubuntu 24.04, glibc 2.39, 20 vCPU, 15 GB of RAM.
- Packages: Ubuntu's own binaries, fetched with `apt-get download` and extracted with `dpkg -x` into a private root. Nothing was installed system-wide.
- Mode: `BINCFI_UNINSTRUMENTED=deny`, which the docs call the supported mode. warn was used only to diagnose.

**Exercising the software, beyond launching it:**

- Each program's **official test suite**, run against the original and the protected binary in the same environment:
  - nginx-tests;
  - Redis `runtest`;
  - PostgreSQL regress, isolation and contrib;
  - MariaDB mtr main plus 22 extended suites;
  - memcached `prove`;
  - HAProxy VTest reg-tests;
  - PHP `run-tests` (12,553 tests);
  - CPython's regression suite (483 files).
- Application-level batteries:
  - Apache: HTTP/HTTPS/h2, rewrite, proxy_fcgi to PHP-FPM, graceful restarts under load;
  - nginx: reloads and binary upgrade;
  - FastAPI: 329 requests covering ECDSA, Fernet, zlib, sqlite and validation errors;
  - PostgreSQL: crash recovery.
- Load benchmarks for performance: wrk, redis-benchmark, pgbench, sysbench, memcslap and CPU microbenchmarks. Each is the median of 3 alternating runs.
- Every discrepancy was reduced to a **standalone repro script** (C01–C19). Each runs on both versions and prints what the original and the protected program do.

## 3. Results by application (snapshot, deny)

| Application (Ubuntu 24.04 build) | Test basis | Original | Protected | Notes |
|---|---|---|---|---|
| nginx 1.24 + 10 dynamic modules | nginx-tests, 453 files / 5,115 subtests | 3 files fail (environment) | identical | HUP and USR1 work; USR2 binary upgrade crashes on the snapshot (C01; fixed on the tip) |
| Apache 2.4.58 (22 modules) + PHP-FPM 8.3 | functional battery + graceful restarts + FPM USR2 | pass | identical | one PCRE JIT warning per worker (C04) |
| Redis 7.0.15 | `runtest`, about 2,860 tests | 0 errors | 1 error | the crash/watchdog stack trace is truncated (C06; `backtrace()` fixed on the tip; gdb still shows `??`) |
| memcached 1.6.24 | `prove t/`, about 175k subtests | identical | identical | |
| MariaDB 10.11 | mtr main 1,105; extended 2,893 | all pass | main all pass; extended 2,887 pass, 0 fail | the 6 not passing are timing self-skips ("Extra checkpoint") |
| PostgreSQL 16.16 | regress 224, isolation 127, 31 contrib | pass | identical with `jit=off` | with the default `jit=on`: backend exit 127, then a cluster crash restart (C02) |
| HAProxy 2.8.30 | VTest, 203 tests | 7 fail | 24 fail | all 17 extra failures are PCRE2 JIT (C03) |
| PHP 8.3.6 | run-tests, 12,553 tests | 132 fail | 883 fail | 335 PCRE JIT warnings (C04), 357 opcache JIT aborts (C05), 59 other (C11, C12, C13) |
| CPython 3.12 | regression suite, 474 files run | 20 files fail | 31 files fail | new: **test_signal SIGABRT (C18)**, test_perf_profiler (C19); test_ctypes exit 127 (C13); captured-stderr warnings (C12); 6 failures appear only under load |
| Python FastAPI service (uvicorn, uvloop, httptools, pydantic-core, orjson, cryptography) | 329 client checks, 2 workers | pass | identical | `import numpy` exits 127 (C15) |
| Varnish 7.1.1 | start-up | runs | cannot start | C14 |
| Node.js 18.19 | start-up | runs | aborts (also with `--jitless`) | C07 |
| OpenJDK 21 | start-up | runs | aborts (also with `-Xint`) | C08 |
| Go: etcd 3.4.30, containerd/ctr, own go1.22 builds | start-up | runs | false violation at start-up | C09 |
| Rust: ripgrep 14.1, fd 9.0 (tip) | 14-check battery: threads, SIMD regex, PCRE2, gzip child, mmap, `fd -x` | reference | identical | `rg -P`: PCRE2 JIT denied, interpreter fallback with one stderr line; tree scan 1.27× slower |

## 4. The failures: 19 reproducible cases

Every case has a script in `~/bincfi-eval/repros/<ID>-*/repro.sh`, with outputs captured on both versions. Classes A–J are explained, with general fixes, in §7.

| ID | Failure | Class | Tip |
|---|---|---|---|
| C01 | nginx USR2 binary upgrade: the new master segfaults (the environment is scrubbed) | C | fixed (`--bincfi-store`) |
| C02 | PostgreSQL `jit=on` (default): dlopen of llvmjit, a store miss, exit 127, cluster-wide crash restart | A2, D | open |
| C03 | HAProxy: any regex is a fatal config error (deny), or a SIGSEGV on match (warn) | A1 | open |
| C04 | PHP PCRE: JIT denied; a warning in every process; the fallback is 6–7× slower | A1, F | open |
| C05 | PHP opcache JIT: the mprotect is denied, PHP carries on, then a CFI violation and SIGABRT | A1 | open |
| C06 | crash backtraces truncated; gdb shows `??`; no symbols cover `.bincfi.text`; in-process profilers name 0 of 400 PC samples (original: 400) | E | partly (`backtrace()`) |
| C07 | Node.js: V8 aborts; with `--jitless`, a false violation (computed builtin entry) | A1, B2 | open |
| C08 | OpenJDK: aborts even with `-Xint` (the template interpreter is generated code) | A1 | open |
| C09 | Go: a data-in-code marker plus only one strong anchor leaves a gap to the end of `.text`, then a false violation | B1 | open |
| C10 | rewriter: more than 12.7 GB and more than 13 min for a 48 MB binary | G | open: containerd still fails, at the 11 GB cap after 93 s (tip) |
| C11 | children with their own environment: SIGSEGV (snapshot); **tip: deny silently becomes warn and RWX mmap is allowed** | C | children of a protected parent: crash fixed, **but deny becomes warn**; a protected binary started directly with an empty environment (`env -i`, a clean service unit) still segfaults |
| C12 | binCFI warnings in the child's stderr, which applications capture as data | F | open |
| C13 | a dlopen store miss is `exit_group(127)`, not a failed dlopen (gconv, ctypes, plugins) | D | open |
| C14 | Varnish: VCL is compiled to `.so` at run time | A2 | open |
| C15 | numpy: AVX-512 FP16 cannot be decoded (capstone 5.0.7), so the module cannot be rewritten | B4 | open |
| C16 | `LD_PRELOAD` agent or allocator not in the store: exit 127 at start-up | D | open |
| C17 | `ulimit -s unlimited` plus `ulimit -v`: no shadow stack can be mapped for a thread | H | open |
| **C18** | **handlers on a sigaltstack: false "ret (shadow stack)" violation, SIGABRT, in about half of launches** | **J** | **open (new)** |
| C19 | CPython `-X perf` / `PYTHONPERFSUPPORT=1`: fatal at start-up | A1 | open |

### The new finding in detail: C18 (shadow-stack ring and asynchronous signals)

**Symptom:**

- CPython's `test_signal` StressTest aborts with `binCFI: CFI violation: ret (return address changed; shadow stack)`.
- The return addresses reported are all legitimate: each is the instruction after its call.
- A standalone C program reproduces it deterministically.
- A CPython process with faulthandler on and a 1 kHz SIGPROF sampling profiler aborts within 2 s, in about half of all launches.

**Mechanism** (tip `src/bincfi/runtime/lookup.s`):

1. Ring entries are ordered by the low 32 bits of the slot address, compared as signed `int32` (`sub; jg`, lines 288–290 and 220–221).
2. A handler that runs on another stack (`SA_ONSTACK`) therefore ranks arbitrarily against the interrupted code's frames.
3. When the handler ranks "above", its first push drops every entry of the interrupted code and reuses their ring indices.
4. `__bincfi_ret` reads `slot` (line 220) and then `R'` and `R'−R` (lines 223–224) in separate loads.
5. A signal that lands between those loads makes the check compare the stack's return address against the *handler's* `R'`.

**Evidence:**

- gdb at the abort: `top=0`, with three popped handler entries above it.
- Forcing the ranking in the C program: "above" aborted in all 9 runs, within milliseconds; "below" in none of 10 (6 s, about 600k signals each).
- Classifying CPython launches by their actual ranking: all 21 recorded runs agree.

**Impact:**

- CPython installs every handler with `SA_ONSTACK` (3.10+). Its main thread has an alternate stack whenever faulthandler is on, which pytest enables by default, as do `-X faulthandler` and `PYTHONFAULTHANDLER`.
- Go, crash reporters (breakpad, crashpad, abseil) and Rust's overflow handler also use alternate stacks.
- Even without the false positive, the silent part is worse for security: after one such signal, every frame that was live is table-checked only. design.md §M5c item 9 (line 407) acknowledges the precision loss ("frames on an alternate signal stack's other side") but not this race.

## 5. Design claims vs. implementation

| Doc claim | Observed |
|---|---|
| "most JITs fall back to an interpreter, as pcre2 does" (usage.md:226, syscalls.md:142, design.md:340) | True of PCRE2 the library; false for the applications on top of it. Of 8 runtime-codegen users tested, only PHP's PCRE use falls back. The rest fail fatally or abort: HAProxy (fatal config error), opcache (keeps going, then a CFI abort), V8 and HotSpot (abort, even in their no-JIT modes), PostgreSQL llvmjit (exit 127, then a cluster restart), Varnish (VCL compile fails), CPython perf (fatal at start-up). |
| deny is "the supported mode" | deny turns every store miss into process death, including inside `dlopen` (`exit_group(127)`, rt.c tip :930–931). Callers' `dlopen` error handling never runs (C02, C13, C16). That is a robustness choice the docs do not weigh. |
| policy and store come from the environment (design §8.3) | Environment scrubbing is routine in cloud software. The tip now passes the store (`--bincfi-store`) but **not the mode**, so a scrubbed child runs in warn and RWX mappings succeed (C11 c): a silent loss of deny. |
| "Signal safety: all live state stays within 128 bytes below `%rsp`" (design.md:301, §M2) | True for the stack. The shadow-stack *ring* is not safe against asynchronous signals across stacks (C18). |
| "gdb works on rewritten programs, but breakpoints on original addresses aren't redirected" (usage.md:326) | gdb backtraces through translated code show `??`: the unwind info is in `.bincfi.eh_frame` (gdb reads only `.eh_frame`/`.debug_frame` by name), and no symbol covers `.bincfi.text` (C06). On the snapshot, Redis crash reports were truncated; the tip fixed `backtrace()`. |
| analysis: strong anchors are FDE starts, exports and entries (`analysis/module.py`) | Correct, but Go binaries have exactly one, so one data-in-code marker blanks 1.6–8.3 MB of `.text` (C09). `.symtab` is never used. |
| ISA support | capstone 5.0.7 cannot decode AVX-512 FP16, which numpy ≥ 1.26 ships (1,418 such instructions), and the module is rejected as a whole (C15). |
| Rewriting is an offline cost | Peak memory is about 0.8–1.2 KB per instruction. libnode (6.7M instructions) needs 7.2–7.9 GB. containerd does not finish within 12.7 GB on the snapshot; on the tip it is faster but reaches an 11 GB cap after 93 s (C10). |

## 6. Performance (snapshot, deny; protected/original throughput)

| Workload | Ratio | Workload | Ratio |
|---|---|---|---|
| nginx small static / index / proxy / gzip | 0.46 / 1.04 / 0.92 / 0.88 | pgbench select-only / TPC-B-like / connect-per-txn | 0.69 / 0.58 / 0.74 |
| nginx regex `return` / HTTPS handshakes | 0.63 / 0.35 | MariaDB sysbench point-select / read-only / read-write | 0.71 / 0.58 / 0.50 |
| Redis SET / GET / INCR / LPUSH | 0.99 / ~1 / 1.15 / 0.94 (network-bound) | memcached (memcslap) | no measurable change |
| Redis LRANGE_100 / MSET / GET pipelined ×16 | 0.42 / 0.46 / 0.40 | FastAPI `/ping`, `/work` (uvicorn, 2 workers) | 0.47, 0.47 |
| Apache + PHP-FPM page | 0.30 | **PHP Zend/bench.php** (CPU) | **10.9× slower** (0.26 → 2.8 s) |
| PHP PCRE interpreter fallback (C04) | 6–7× slower | **Python CPU mix** | **4.6× slower** (0.31 → 1.41 s) |

Start-up and memory:

- `python3 -c pass` goes from 16 ms to 90 ms through `bincfi run` (28 ms when the loader is called directly), and `php -r ''` from 6 to 13 ms.
- Idle PSS grows by 0.3–3 MB per process.
- The store holds 0.9 GB.

**Pattern:** I/O-bound and syscall-bound work costs about 0–10%. Code that is dense in calls and indirect branches costs 2–3×: TLS, pipelined Redis, query executors. Bytecode interpreters lose 4.6–11×. Interpreter dispatch is one indirect jump per bytecode. In binCFI that becomes a call to a check routine, a table lookup, a `ret $128` that the CPU cannot predict, and the original jump run again. This is the design's own microbenchmark cost (design.md "M5c performance", 3–5×) showing up at whole-program scale. **General fix:** a per-site inline target cache (last checked target to translation, jumped through memory so the BTB predicts it), and translating indirect jumps into direct jumps to checked trampolines instead of call → `ret $128` → re-run (catalog Class I).

## 7. General solutions

None of these recognize a program, a version or an instruction pattern. The catalog's §2 has the full reasoning, and the rejected alternatives under each case.

| Class | Problem | General solution |
|---|---|---|
| A1 | anonymous executable memory (JITs, perf trampolines) | **S-A1: translate at the W→X transition.** Keep the pages non-executable and translate basic blocks lazily into a code cache, with the same checks as static code. Handle self-modifying code with write-protection or invalidation (DynamoRIO/QEMU practice), including dual-mapped JIT heaps. Nothing in it depends on the JIT engine. *S-A1-lite* (compatibility only, explicit opt-in): push R′ for calls into `K_ANON` code, and turn execution faults at original addresses into checked R→R′ resumes. |
| A2, D | ELFs created or chosen at run time; a store miss at dlopen | **S-A2: rewrite at load time**, keyed by build-id or content hash, with a fast native rewriter. Until then, a store miss in `dlopen` should **fail the dlopen** (`dlerror`), not exit; callers already handle that. Prewarm should also read `LD_PRELOAD` and `/etc/ld.so.preload`. |
| B1 | anchor starvation (Go) | Rank anchor evidence: strong (FDE, export, entry, init arrays), medium (`.symtab`), weak (data words and relocations that point into a gap and decode cleanly); weak anchors lose on conflict; re-blame cascades. **Prototyped, without touching binCFI:** it fixes stripped and unstripped Go programs. |
| B2 | computed code addresses (V8) | Function-entry evidence (padding-aligned instruction starts, FDE, symbol, direct-call target) joins the indirect-call target set; quantify the precision cost. |
| B3 | synthetic return addresses (Go `goexit+1`, makecontext) | Returns may also target materialized code constants, or the shadow stack learns pushes of materialized code addresses, instead of glibc patterns P1–P12. |
| B4 | ISA coverage | A table-driven length and control-flow decoder for the whole encoding space. Every VEX/EVEX/XOP/REX2 instruction is a non-branch, so its length is all that is needed. Never reject a module because of an unknown non-branch. |
| C | policy in the environment | Pass the mode with the store (`--bincfi-mode`); the default for a process the binCFI loader starts is deny; a root-owned `/etc/bincfi/policy`; the environment may only tighten the mode. |
| E | observability | Write the translated FDEs to the standard `.eh_frame`/`.eh_frame_hdr` names in the copy (or register them with gdb's JIT interface); emit a symbol table for `.bincfi.text` from the original symbols; provide a documented R′→R map for perf, addr2line and crash reporters. |
| F | diagnostics on stderr | Non-fatal diagnostics go to `BINCFI_LOG`, syslog or journald; only fatal events go to fd 2. |
| G | rewriter scale | A compact native IR (about 50–100 B per instruction), function-at-a-time streaming, disk-backed tables: memory linear in code size, under 1 GB for 50 MB of text. |
| H | shadow-stack reservation | Size the ring from the actual thread stack (seen at `clone`) and grow it on demand; if a reservation fails, degrade that thread to the table check with a diagnostic. |
| I | indirect-branch cost | Per-site inline target caches; direct jumps to checked trampolines; superblocks for hot dispatch loops. |
| J | ring vs. asynchronous signals | The signal trampoline pushes a **barrier entry** (slot 0) and the `rt_sigreturn` hook pops to it, so handlers never see or reuse the interrupted entries. Read an entry with one 16-byte load. Order entries by stack (base recorded in the barrier), not by raw low-32 address. |

**On pattern matching:** the tip's compatibility layer (compat.md P1–P12: glibc `makecontext`, `__restore_rt` and similar) is already instruction-pattern based. That is workable for one libc with a test matrix (2.28–2.44). The failures above show it does not scale to runtimes (Go, V8, HotSpot, CPython perf trampolines, opcache). Each needs a rule derived from ELF and x86 semantics, or from run-time events the loader already intercepts, as in the table.

## 8. Tip double-check (`8a9fd75`, equal to `decf00d`)

- **Fixed:**
  - C01 (store passed to followed children);
  - C06 partly: `backtrace()` works through translated FDEs, but gdb and addr2line still cannot;
  - C11 a′ and b: children of a protected parent no longer crash. C11 a still segfaults: a rewritten binary started directly with no `HOME`/`BINCFI_STORE` cannot find the store, and loads original libraries.
- **Regressed in security:** C11 c. A child whose environment was scrubbed no longer crashes; it silently runs in warn, and RWX mmap is allowed.
- **Unchanged:** C02–C05, C07–C10, C12–C17, and both new cases, C18 and C19. C10 is faster on the tip but still fails on containerd.

## 9. Caveats

- Single host (WSL2, a Raptor Lake laptop CPU). Performance numbers are indicative: medians of 3 alternating runs on a shared machine.
- Ubuntu 24.04 builds only. Other distributions' builds (CET, `-fcf-protection`, LTO) were not tested.
- Production traffic was not replayed. The test suites plus targeted batteries are a proxy.
- The performance root cause (§6) is inferred from the code and from where the losses cluster. I did not measure it with hardware counters.
- Hardware CET: rewritten files have their SHSTK and IBT bits cleared (documented, cases.md:1906). On hosts that enable user shadow stacks, a protected process therefore trades hardware return protection for binCFI's software ring, which C18 shows signals can silently empty. This WSL kernel has no user shadow-stack support (`CONFIG_X86_USER_SHADOW_STACK` is not set), so that interplay was not tested.
- Rust coverage: CLI programs (ripgrep, fd) and Rust extension modules in Python (pydantic-core, orjson, cryptography). No standalone Rust network server (tokio/hyper) was tested. Ubuntu 24.04 ships none, and I did not build one.

## 10. Addendum (2026-12-24): two more cases, found while building the re-run harness

- **C20: library upgrades stop protected programs.**
  - At 06:37 today, unattended apt upgraded glibc from 2.39-0ubuntu8.13 to 8.14.
  - Every protected binary (both builds) then refused to start. First error: "loader is stale", exit 127.
  - After `install-loader` (what binCFI's apt hook does), they still failed: `denied: not instrumented: libm.so.6`, exit 127.
  - They worked again only after a full re-prewarm (24–80 s here).
  - binCFI documents this as an accepted limitation. Still, its apt hook refreshes only the loader. With the hook installed, a routine glibc update still takes down every protected service at its next restart, and needrestart restarts services right after an upgrade.
  - Likelihood: high (4 glibc updates on this machine Sep–Dec 2026).
  - General fix: the upgrade hook re-prewarms the store entries whose source files changed, before services restart.
- **C21: `rewrite`/`prewarm` with a bare program name silently skips its dependencies.**
  - The rewrite exits 0, and its own "not in the store" check stays silent. The copy then exits 127.
  - Cause: `ld.so NAME` is looked up on the library path; the trace's failure is ignored (deploy.py:142). `./NAME` does not help, because pathlib drops the `./`.
  - The documented demo (usage.md:255) has this form and works only because it needs nothing but libc.
- Both have repros: `repros/C20-*`, `repros/C21-*`, with snapshot and tip outputs, and sections in `repros/CATALOG.md`.
- The whole evaluation can now be re-run against any binCFI commit with `~/bincfi-eval/bce` (see `~/bincfi-eval/RUNBOOK.md`).
- First re-runs, after `bce refresh`:
  - snapshot quick suites: identical to 12-23;
  - tip nginx-tests (not run on tip before): identical to the original (3 environment failures, 5115 subtests).
