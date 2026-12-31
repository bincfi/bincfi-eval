# binCFI failure catalog: repros, analyses, and general fixes

Every case below has a self-contained script in `~/bincfi-eval/repros/<ID>-*/repro.sh`. Each script runs the original program and the protected one side by side, and prints what each does.

- `./repro.sh` runs against the **snapshot**: binCFI `4c74ccc` ("M5e part 1"), the version the main investigation used.
- `BCV=tip ./repro.sh` runs against the **tip**: `8a9fd75` ("Release 0.2.0"), cloned into `~/bincfi-eval/tip`, with its own loader (`~/bce-lt`) and store. `setup-tip.sh` builds the tip binaries.
- The captured runs are in `output-snap.txt` and `output-tip.txt`.
- `BCV=m5d ./repro.sh` runs against `2fe96d9` (merge of PR#9, "M5d: a software shadow stack that works like CET's"), made with `bce add m5d 2fe96d9`. Its results are in `~/bincfi-eval/runs/m5d/repro/`; section 1 ends with what changed.
- `~/bincfi-eval/bce repro <variant>` runs all of them against any variant, including a new binCFI commit, and reports which failures are still present (`checks.tsv`). See `~/bincfi-eval/RUNBOOK.md`.

**Setup used by the scripts:**

- `common.sh` sets `BINCFI_UNINSTRUMENTED=deny` (the mode the docs call supported).
- Packages are Ubuntu 24.04 `.deb`s, extracted with `dpkg -x` into `~/bincfi-eval/root`; nothing was installed system-wide.
- The repository `~/claude-projects/binCFI` was only read, never written.

"Real-world likelihood" says whether ordinary deployments hit the case, or whether it is theoretical.

## 1. Summary

| ID | What fails | Hit by | Snapshot | Tip | Likelihood |
|---|---|---|---|---|---|
| C01 | nginx binary upgrade (`USR2`): the new master segfaults | nginx, and any self re-exec that clears the environment | FAIL | **fixed** | high: the documented zero-downtime upgrade |
| C02 | PostgreSQL's default `jit=on`: the backend exits 127, and the postmaster kills every session and runs crash recovery | PostgreSQL 11+ (Debian/Ubuntu ship llvmjit) | FAIL | FAIL | high: any query above `jit_above_cost` |
| C03 | HAProxy refuses any config that has a regex (deny), or segfaults on the first match (warn) | HAProxy built with PCRE2 JIT (distro default) | FAIL | FAIL | high: `path_reg`, `hdr_reg`, `map_reg`, `replace-*` |
| C04 | PHP `preg_*`: a warning in every process, and the interpreter fallback (7.6× slower than its own interpreter run natively) | PHP (`pcre.jit=1` default) | degraded | degraded | certain for PHP |
| C05 | PHP opcache JIT: mprotect is denied, then a CFI violation, then SIGABRT | PHP 8 with `opcache.jit_buffer_size>0` | FAIL | FAIL | medium: opt-in, widely recommended |
| C06 | Crash diagnostics: Redis's crash/watchdog stack trace is truncated; gdb shows `??` frames; no symbols cover translated code | all programs (crash reporting, gdb, profilers) | FAIL | partly fixed (`backtrace()`) | high for operations |
| C07 | Node.js: V8 aborts with a false "OOM"; with `--jitless`, a false CFI violation at start-up | Node.js, any V8 embedder | FAIL | FAIL | certain for Node |
| C08 | OpenJDK cannot start, even with `-Xint` | every JVM workload | FAIL | FAIL | certain for Java |
| C09 | Every Go binary that links `crypto/*`: false CFI violation at start-up | etcd, containerd, every Go service | FAIL | FAIL | certain for Go |
| C10 | The rewriter needs more than 12.7 GB and 13 minutes for a 48 MB binary (containerd) | large binaries (Go, browsers, LLVM) | FAIL | FAIL (11 GB cap hit after 93 s) | high for big binaries |
| C11 | Children started with their own environment: SIGSEGV (snapshot); on the tip, **deny silently drops to warn** | PHP `proc_open($env)`, Python `subprocess(env=)`, sudo, systemd | FAIL | crash fixed for children of a protected parent; a protected binary started directly with an empty environment still segfaults; **security downgrade** | high |
| C12 | binCFI warnings land in stderr that applications capture as data | `2>&1`, `stderr=STDOUT`, proc_open pipes | FAIL | FAIL | high in scripts and tools |
| C13 | A dlopen store miss kills the process (exit 127) instead of failing the dlopen | plugins, gconv, PAM, NSS, SASL, ODBC… | FAIL | FAIL | high |
| C14 | Varnish cannot start: each VCL is compiled to a `.so` at run time and loaded with dlopen | Varnish; anything that compiles native code at run time | FAIL | FAIL | certain for Varnish |
| C15 | numpy's core module cannot be rewritten (AVX-512 FP16 is undecodable), so `import numpy` exits 127 | numpy ≥ 1.26 and the whole data/ML stack | FAIL | FAIL | certain for numpy |
| C16 | `LD_PRELOAD` of a library that isn't in the store: exit 127 at start-up | APM/profiling agents, allocator preloads, libfaketime | FAIL | FAIL | high in cloud |
| C17 | `ulimit -s unlimited` plus an address-space limit: "cannot map a shadow stack for a thread" | batch/HPC, systemd `LimitAS=`, overcommit=2 | FAIL | FAIL | low to medium |
| C18 | Signals whose handler runs on a sigaltstack: false "CFI violation: ret (shadow stack)", then SIGABRT | CPython with faulthandler on (pytest's default, `-X faulthandler`, `PYTHONFAULTHANDLER`), sampling profilers, any `SA_ONSTACK` handler for asynchronous signals | FAIL | FAIL | high where it applies: about half of all launches (ASLR decides); with a 1 kHz SIGPROF profiler it aborts within 2 s |
| C19 | CPython 3.12 perf support (`-X perf`, `PYTHONPERFSUPPORT=1`): fatal error at interpreter start | Python services profiled with `perf` | FAIL | FAIL | medium: opt-in, production profiling |
| C20 | A library upgrade is a store miss. In deny mode, every protected program that uses the library exits 127 until `bincfi prewarm` is re-run. After a glibc update the loader is also stale, and every protected program exits 127. The apt hook refreshes only the loader | every host that applies updates (Ubuntu cloud images run unattended-upgrades by default) | FAIL (documented limitation) | FAIL (documented limitation) | high: it happened here on 2026-12-24 (glibc 2.39-0ubuntu8.13 → 8.14); 4 glibc updates on this machine Sep–Dec 2026 |
| C21 | `bincfi rewrite NAME --prewarm` and `bincfi prewarm NAME`, with a program named without a directory part (`NAME` or `./NAME`), silently skip every dependency beyond the base set. The rewrite exits 0; the copy exits 127 | anyone who runs the documented `bincfi rewrite demo -o demo.cfi --prewarm` form from the program's directory | FAIL | FAIL | high: the natural invocation; the docs' own example form |
| C22 | Since M5d: a program that switches stacks with its own code (not glibc's `swapcontext`/`longjmp` or libgcc's unwinder) stops at the first return after the switch: false "CFI violation: ret (return address changed; shadow stack)", SIGABRT | **every Go program**; PHP fibers (`Fiber`, PHP 8.1+); other coroutine libraries with their own switch (boost.context and what uses it) | ok | ok (**FAIL on m5d**) | certain for Go; certain for PHP code that uses fibers |
| C23 | `bincfi prewarm` given a binCFI copy (not the original program) rewrites the copy again and files the result under the original's build-id, which copies keep. Nothing warns. On m5d some copies are refused instead, with a misleading "unsupported return (retf)" | scripts that prewarm an install tree of copies (this evaluation's own build script did) | FAIL | FAIL | low to moderate: the docs show prewarm with originals, but nothing stops the other use |
| C24 | A jump table whose base GCC keeps in a caller-saved register across a call to a same-module function that does not write it (`-fipa-ra`, on at -O2) is not recognized, because the walk treats every call as clobbering every caller-saved register: the site stays an `ijmp` allowed only CALL and RET targets, so every case is a false CFI violation (SIGABRT) | **GTK 3 programs on X11** (both tested stop at start-up: gedit, evince; libXi 1.8.1 has the shape at 0x6504, reached during start-up); GCC 13 -O2 makes it from a plain `switch` after a call to a small local function | not run | not run (**FAIL on m14**) | high: both GTK 3 programs tested stop before their window shows |
| C25 | Retpolines: every indirect call goes through a thunk that overwrites its own return address with the target (`call 1f; pause; lfence; ...; 1: mov %r11,(%rsp); ret`); the shadow stack takes it for a changed return address: false "CFI violation: ret (return address changed; shadow stack)", SIGABRT at the first indirect call | **clang-built OpenSSH** (its configure adds `-mretpoline` for clang unless `--without-hardening`: the Bin-CFI paper's clang ssh/scp experiment); anything built with clang `-mretpoline` or GCC `-mindirect-branch=thunk` | FAIL | not run (**FAIL on m14**) | certain for clang-built OpenSSH; low elsewhere (GCC-built distro packages rarely use user-space retpolines; CET has the same conflict, so GCC refuses `-mindirect-branch=thunk` with `-fcf-protection`) |

Verified to work (functional suites identical to the original, snapshot, deny):

- nginx: 5115 subtests, plus 10 modules and HUP/USR1;
- Redis: about 2860 tests;
- PostgreSQL with `jit=off`: 224 regression, 127 isolation and 31 contrib suites;
- MariaDB: 1105 main and 2893 extended tests;
- memcached: about 175k subtests;
- Apache 2.4 with 22 modules, mod_ssl, http2 and proxy_fcgi, plus graceful restarts;
- PHP-FPM, including its USR2 reload;
- Python FastAPI/uvicorn/pydantic-core/orjson/cryptography.
- Rust: ripgrep 14.1 and fd 9.0 (tip), 14-check battery identical; `rg -P` falls back from the PCRE2 JIT (`~/bincfi-eval/work/rust/test.sh`).

**CPython 3.12 regression suite** (tip, deny, `-j` parallel, `--timeout 600`; the `test` package is Ubuntu's `libpython3.12-testsuite`; the original was run the same way):

- Files: 474 of 483 run. The original fails 20 test files; the protected run fails 31.
- Five files hang or exit non-zero in the *original* as well (test_threading, test_interpreters, test__xxsubinterpreters, test_exceptions, test_repl), so both runs exclude them from the comparison.

| Test files failing only under binCFI | Cause | Case |
|---|---|---|
| test_signal (the worker dies with SIGABRT) | false shadow-stack violation; handlers run on faulthandler's sigaltstack | **C18** (new) |
| test_ctypes (the worker exits 127) | `ctypes.CDLL("libGL.so.1")`, a system library missing from the store, kills the process; the original loads it, and would raise a catchable `OSError` if it were absent | C13 |
| test_perf_profiler (5 tests) | perf trampolines: executable memory denied | **C19** (new) |
| test_subprocess (2), test_asyncio.test_events (3) | `binCFI: WARNING: exec not followed` in the child's captured stderr | C12 |
| test_generators (1), test_pdb (1), test_multiprocessing_{fork,forkserver,spawn}.test_processes, test_asyncio.test_runners (timed out) | only under the parallel run's load (load average 10–13); each passes in isolation, 2–6 times | not reproduced |

### What changed on m5d (`2fe96d9`, measured 2026-12-24)

`bce full m5d`; details in `~/bincfi-eval/runs/m5d/SUMMARY.md` and `runs/m5d/repro/<id>.txt`.

- **Fixed by M5d:** C18 (the sigaltstack race in the shadow-stack ring: 0 failures in 6 C runs, 6 CPython stress runs and 4 profiler runs, with the alternate stack both below and above the thread stack) and C17 (threads under `ulimit -v` with `ulimit -s unlimited`). C01 was already fixed on tip.
- **New: C22.** M5d's shadow stack is strict, with no fallback, so a stack switch it does not follow is fatal. The docs admit this (usage.md section 9). It turns C09 from "Go programs that link crypto" into **every Go program**: a plain hello-world now stops too. C09's disassembly gap is still there; its check now looks for the gap itself.
- **Unchanged:** C02 to C08, C10 to C16, C19 to C21 still reproduce.
- **Also found while timing m5d: C23** (prewarm of a copy). It was present before M5d too; on m5d it shows as 3 refused PostgreSQL copies.

## 2. Root-cause classes, and general solutions

The 23 cases fall into eleven classes (A–H, J, K, L); class I covers performance, which no single case tracks. The proposed solutions are meant to work across software and versions: none recognizes a particular program's instructions or data layout. Fixes that would match one program's code or data layout (Go's marker bytes, V8's builtin table, `runtime.goexit`, PHP's opcache layout) are listed as **rejected** under each case: they break with the next version or the next program.

### Class A: code that exists only at run time (C02, C03, C04, C05, C07, C08, C14, C19)

There are two kinds:

- **A1, anonymous executable memory** (JITs): V8, HotSpot, PCRE2-JIT, opcache, LLVM ORC.
- **A2, ELF files created at run time and loaded with `dlopen`**: Varnish's `vgc.so`, PostgreSQL's `llvmjit.so` (present on disk, but never prewarmed, since libLLVM is a documented gap), cffi/numba/Triton/torch-inductor compiled objects.

Observed behaviour today:

- deny returns EACCES. Programs react in four different ways: interpreter fallback (PHP pcre), fatal config error (HAProxy), abort (V8, HotSpot), or carrying on as if the JIT worked (opcache: C05).
- warn lets JIT code run, and it faults the first time it executes a native `ret` back into rewritten code. Root cause, verified on HAProxy: the SIGSEGV is at `libpcre2-8.so+0x4a4a7`, the instruction after `call *%rsi` in the **original, non-executable** text. binCFI's paired calls push original return addresses, and only translated `ret`s map them to translations.

**General solutions:**

- **S-A2 (load-time rewriting of every ELF that gets mapped).** Rewrite at `dlopen`/`mmap(PROT_EXEC)` of a file that has no store copy, keyed by content hash when there is no build-id. This is M6's `wait` mode made synchronous.
  - Correctness needs nothing app-specific.
  - The cost is first-load latency, so the rewriter must be fast for small modules. A `vgc.so` is a few KB; a C-level rewriter does that in milliseconds.
  - This also removes C13, C16 and most of C02.
- **S-A1 (CFI for anonymous code through translation at the W→X transition).** binCFI already hooks every `mmap`/`mprotect` that adds `PROT_EXEC`. Instead of refusing or allowing:
  1. Keep the pages non-executable, and register the range as code that is to be translated lazily.
  2. On the first transfer into the range (a CFI-checked call or jump finds a `K_JIT` target in the GTT), translate the target's basic block into a code cache, with the same instrumentation as static code: indirect branches go through the GTT check, and calls are paired. Then continue in the translation. This is a dynamic binary translator limited to JIT regions.
  3. JIT code that changes (inline caches, code GC): write-protect translated source pages. On a write fault, or the next `mprotect(PROT_WRITE)`, invalidate the affected translations. This is standard self-modifying-code handling (DynamoRIO, QEMU). Dual-mapped JIT heaps (memfd mapped twice) are handled by hooking `mmap` of the same fd/inode with `PROT_EXEC`.
  4. Exits from JIT code into static code go through the GTT lookup, as cross-module jumps already do, so the policy for static targets stays exactly the same. Returns into JIT frames need a return-target rule for `K_JIT`: the translated return addresses of the code cache.

  This works for any JIT because it never interprets the JIT's code beyond x86 semantics. The cost is DBT overhead inside JIT code, typically 10–40%.
- **S-A1-lite (compatibility without CFI inside the JIT region; weaker, but simple).** It removes the faults of warn mode. It does not protect the JIT code itself, so it is acceptable only as an explicit per-program policy.
  1. When a checked call's target is `K_ANON`, push the **translated** return address R′ instead of R. The check routine already looks the target up, so it knows the class at run time. The JIT's native `ret` then lands in translated code.
  2. Treat execution faults at an original address R of a rewritten module (SIGSEGV with `si_addr == RIP` in a `PROT_NONE`-exec original text) as transfers from untranslated code. Checked transfers never go to R. Apply the coarse policy (R must be a valid target) and resume at R′. That costs one signal per JIT→static transition. It is fine for PCRE2 (a few per match), too slow for V8 or HotSpot.

**Rejected:** recognizing specific JIT engines' call stubs or code layouts.

### Class B: incomplete static knowledge of code and targets (C09, C07, C15, and the Go return case in §3 C09)

BinCFI is only as robust as its code and target discovery. Any miss is a crash in deny mode. Four general gaps were found:

1. **Anchor starvation (C09).** binCFI's strong anchors are `.eh_frame` function starts, exported symbols and entry points. Go binaries have **exactly one** (the entry point).
   - The error correction turns everything from an error "to the next anchor" into data. One data-in-code marker (Go's `crypto/internal/boring/sig`) therefore blanks the rest of `.text`.
   - **General fix:** rank anchor evidence, and let weak anchors lose on conflict.
     - Strong: FDE, exported symbol, entry, init/fini arrays.
     - Medium: `.symtab` FUNC symbols, which are ELF-standard and present unless stripped.
     - Weak: pointer-sized words in non-executable segments, and relocated pointers, that point into a gap and decode cleanly to a terminator.
     - Then re-blame cascades ("branch into a gap") once the root gap shrinks.

     **Validated by prototype** (`~/bincfi-eval/experiments/`, wrapping the tip's code without changing it):
     - `.symtab` anchors fix the unstripped program.
     - Data-pointer anchors fix the **stripped** program (78 anchors, one round). On the PIE net/http service they shrink the 1.6 MB gap to the marker's 15 bytes.
     - One candidate (`0x609e68`, a data word that happens to point into the middle of a `jne`) shows that weak anchors must be droppable.
   - Direct-call targets alone found 0 new anchors: Go code past the marker is reached only through pointers.
2. **Computed code addresses (C07).** The libnode analysis found **0 gaps** and 6.7M instructions. V8's JSEntry is decoded code, but its address is computed as blob base + offset from a table, so it is in no target class (RA/ES/CK/CC).
   - **General fix:** add *function-entry evidence* to the indirect-call target set: an instruction start that follows inter-function padding, an FDE start, a symbol, or a direct-call target. JSEntry is 32-byte aligned after `int3` padding.
   - Cost: a measurable loosening of the call-target set. The paper's call targets (CK ∪ ES ∪ CC) are already mostly function entries.
3. **Synthetic return addresses (found after fixing C09 in the prototype).** Go writes `runtime.goexit+1` (built by a RIP-relative `lea`) as the return address of every new goroutine. glibc's `makecontext` and coroutine libraries do the same kind of thing.
   - The return policy (RA only) rejects these. The tip handles glibc with instruction patterns (compat.md P1–P12).
   - **General fix:** returns may also target *materialized code constants* (`lea`/`mov` immediates and data words that are code addresses), with a precision cost to quantify. Better still: have the shadow stack learn pushes of materialized code addresses (stores of a CK value to a stack slot).
4. **Decoder coverage (C15).** capstone 5.0.7 cannot decode AVX-512 FP16 (EVEX map 5/6), and one undecodable instruction at an anchor rejects the whole module.
   - **General fix:** binCFI needs only an instruction's length, whether it is a control transfer, and its RIP-relative operand. All x86 control transfers are in the legacy maps 0/1, so any VEX/EVEX/XOP instruction is a non-branch. Its length follows from the prefix structure (map, ModRM, SIB, displacement, immediate per map/opcode class).
   - A table-driven length/flow decoder over the whole encoding space, including REX2/APX, makes future ISA extensions a non-event.
   - Alternatively, use a decoder generated from the vendor spec (Intel XED, or LLVM MC as in capstone v6).
   - Never reject a module because of an unknown non-branch.

5. **Jump tables the walk does not recognize (C24, found 2026-12-25 on m14).** GCC's `-fipa-ra` keeps the table
   base in a caller-saved register across a call to a same-module function that never writes it; the walk assumes
   the call clobbers it and loses the base (it does find the bound). Built with `-fno-ipa-ra`, the same source is
   recognized.
   - Breadth on m14's store (649 modules of the cover apps): 2903 `notrack` indirect jumps are left as plain `ijmp`
     (a `notrack` jump is GCC's switch dispatch under `-fcf-protection`): libLLVM 20 2087, libLLVM 18 801,
     libgallium 8, libwayland-client 2, and one each in libc (`__res_context_query`: a one-entry table read at a
     fixed address), libpng16, libpango, libseccomp and libXi. Of the six outside libLLVM and libgallium, four keep
     the base in a caller-saved register (libpango %r8, libwayland-client %r11 and %r10, libpng16 %r9): likely
     C24's cause, to be confirmed by the fix. libseccomp's base is in callee-saved %r14, and libc's is a one-entry
     table read at a fixed address: other causes. Each is a violation only when it runs.
   - **General fix:** a callee clobber summary: a direct call to a function in the same module writes only the
     registers that function (and what it calls, transitively) writes; unknown and indirect calls keep the ABI's
     full set. Exact, not a heuristic: a direct call is not interposable. Plan: ~/bincfi-eval/issues/C24.md.

**Rejected:** recognizing Go's marker bytes, Go's moduledata/pclntab layout (which changes across Go versions), V8's builtin tables, or `goexit` by name or shape.

### Class C: the security policy travels in the environment (C01, C11)

The mode (`BINCFI_UNINSTRUMENTED`) and, on the snapshot, the store (`BINCFI_STORE`/`HOME`) are read from `envp`.

- Many programs clear or replace the environment for their children: nginx, sudo, systemd, cron, PHP `proc_open`, Python `subprocess(env=…)`, Go `exec.Cmd.Env`, Apache suexec.
- The tip passes the store as `--bincfi-store` to followed children, which fixes the crashes (C01, C11 a′, C11 b). **The mode is not passed:** such a child runs in **warn**, where `mmap(PROT_EXEC)` succeeds (C11 c), and the parent's deny guarantee is lost without notice.

**General fix:**

- Make the policy part of the process lineage and the system, not the environment. The loader passes `--bincfi-mode` along with `--bincfi-store`.
- The default for any process the binCFI loader starts is **deny**. That is consistent with format 6, where warn only turns an immediate exit into a later crash.
- A root-owned `/etc/bincfi/policy` may set per-program exceptions.
- The environment may only make the mode *stricter*.

### Class D: a store miss is fatal at dlopen (C02, C13, C14, C16), and after upgrades (C20)

Deny calls `exit_group(127)` inside `dlopen`. Callers are written to handle `dlopen` failure:

- PostgreSQL "probes availability of JIT provider";
- PHP and Python report a missing optional module;
- PAM, SASL and NSS fall back.

Killing the process turns a missing optional feature into an outage. For PostgreSQL, that means a cluster-wide crash restart: 1–15 s of downtime here, and minutes on large data directories during the fsync.

**General fix:**

- In deny, make `dlopen` of a store miss **fail** (NULL, with `dlerror` = "binCFI: not instrumented: PATH"), and keep `exit` only for start-up dependencies (`DT_NEEDED`, `LD_PRELOAD`).
- Combine this with S-A2 (load-time rewriting) so that misses become rare.
- Security is unchanged: the module is never mapped.

### Class E: observability (C06)

The tip adds translated FDEs, so `backtrace()` works. Three problems remain, all general:

- The FDEs live in a section named `.bincfi.eh_frame`, and gdb reads unwind data only from `.eh_frame`/`.debug_frame`.
- No symbol covers `.bincfi.text`: 0 of 3541 FUNC symbols, and `gdb info symbol` finds none. gdb, perf, eBPF profilers (Parca, Pyroscope), crash reporters and `addr2line` therefore cannot name translated frames.
- uprobes and USDT probes placed at original addresses never fire, because original code never executes (analysis; needs root to demonstrate).

**General fix:**

- Emit standard artifacts for translated code:
  - a `.symtab` with one symbol per translated function (`name` → its translation range, with a suffix);
  - unwind data under a name tools read (`.debug_frame`, or a companion debug file through `.gnu_debuglink`);
  - for loaders that don't use section headers, the merged `PT_GNU_EH_FRAME` already present.
- Provide an R′→R map in a documented format (`.bincfi.map` exists), with gdb/perf helpers.
- For probes: relocate uprobe/USDT offsets to translations (rewrite `.note.stapsdt` addresses in the copy).

### Class F: diagnostics on the program's stderr (C12)

Non-fatal warnings ("exec not followed", "not instrumented", "executable memory…") are written to the child's fd 2. Programs capture that as data (`2>&1`, `stderr=STDOUT`, proc_open pipes, CGI). **General fix:** non-fatal diagnostics go to `BINCFI_LOG` (it exists on the tip), syslog or journald by default. Only fatal events (violation, deny exit) go to stderr.

### Class G: rewriter scalability (C10)

Measured peak memory and time:

| Binary | Peak memory | Time |
|---|---|---|
| mariadbd (2.57M instructions) | 2.8 GB | 63 s |
| libnode | 7.2–7.9 GB | 161–203 s |
| libnode analysis only (6.7M instructions) | 5.3 GB | 201 s |
| containerd (48 MB) | more than 12.7 GB | more than 13 min (stopped) |

That is roughly 0.8–1.2 KB per instruction. **General fix:** a compact representation (struct-of-arrays in native code, about 50–100 B per instruction), function-at-a-time streaming, and disk-backed side tables. Target: memory linear in code size, at under 1 GB for 50 MB of text.

### Class H: shadow-stack reservation policy (C17)

The ring is sized from `RLIMIT_STACK`, up to 4 GiB per thread, with `MAP_NORESERVE`. **General fix:**

- Size the ring from the thread's actual stack, which binCFI already sees at `clone`, instead of the limit. Grow it on demand with a guard page.
- If the reservation fails, degrade to the table check for that thread and say so, instead of failing thread creation.

### Class I: performance cliffs (no repro directory; scripts in `~/bincfi-eval/perf/`)

Measured on the snapshot in deny mode: throughput is the protected value divided by the original, median of 3 alternating runs; for CPU benchmarks, time is shown as original → protected.

| Workload | Ratio | Workload | Ratio |
|---|---|---|---|
| nginx small static file | 0.46 | Redis SET / GET / INCR (redis-benchmark) | 0.99 / ~1.0 / 1.15 (network-bound) |
| nginx index / proxy / gzip | 1.04 / 0.92 / 0.88 | Redis LRANGE_100 / MSET / GET -P16 | 0.42 / 0.46 / 0.40 |
| nginx regex `return` | 0.63 | pgbench select-only / TPC-B-like / connect-per-txn | 0.69 / 0.58 / 0.74 |
| nginx HTTPS (TLS handshakes) | 0.35 | MariaDB sysbench point-select / read-only / read-write | 0.71 / 0.58 / 0.50 |
| Apache + PHP-FPM page | 0.30 | memcached (memcslap) | no measurable change (client-bound) |
| FastAPI `/ping` / `/work` | 0.47 / 0.47 | **PHP Zend/bench.php** | 0.26 s → 2.8 s (**10.9× slower**) |
| PHP PCRE, interpreter forced (C04) | 6–7× slower | **Python CPU mix** | 0.31 s → 1.41 s (**4.6× slower**) |

Start-up and memory (`perf/startup-rss.txt`):

- `python3 -c pass` goes from 16 ms to 90 ms through `bincfi run` (28 ms when the loader is called directly), and `php -r ''` from 6 ms to 13 ms.
- Idle PSS grows by about 1.2 MB for redis-server, 3 MB for the postgres postmaster, and 0.3 MB for a PHP-FPM worker.
- The store holds 0.9 GB for this evaluation's modules.

**Root cause (a hypothesis from the code and the numbers; I did not profile it with hardware counters):** the large losses come from code that is dominated by indirect branches.

- Interpreter dispatch: PHP and CPython use computed goto.
- TLS and crypto code makes many indirect calls through function tables.
- Redis pipelines and MSET run hot paths of short calls.

In binCFI, every indirect jump is a routine call: lookup, then `ret $128`, then the original jump runs again. Every return is a ring check plus a table fallback. An interpreter's per-opcode `jmp *%rax` therefore becomes about 30 instructions, including a return the CPU cannot predict. The design states the cost (design.md, "M5c performance": 3–5× on call/return microbenchmarks). The interpreter results show the same cost at the scale of a whole program.

**General fix:** none of these rely on recognizing a program.

1. **A per-site inline target cache.** Each indirect site gets a small writable cache: the last 1–2 checked (target, translation) pairs. On a hit, the site jumps through memory with `jmp *cache(%rip)`, a jump the BTB predicts. On a miss, it takes the full check. The cache sits in the runtime's protected state area, so an attacker cannot write it any more easily than the existing tables.
2. **Translate an indirect jump into a direct jump to a checked trampoline**, instead of call → `ret $128` → re-run. That avoids the return the CPU cannot predict.
3. **Profile-guided superblocks for hot dispatch loops.** This is ordinary dynamic binary translation practice and is independent of the program.

Measure with `perf stat -e branch-misses` before and after.

### Class J: asynchronous signals and the shadow-stack ring (C18)

The ring is per thread and shared by the interrupted code and every signal handler that runs on that thread.

**How it works today:**

- Entries are ordered by the **low 32 bits of the slot address**, compared as signed `int32` (`sub; jg`).
- A push first drops every entry "at or below" its slot.
- A return check reads the top entry's `slot`, then `R'` and `R'−R`, in **separate loads**.
- Signal delivery does not mark the ring at all.

**What goes wrong when a handler runs on another stack** (a sigaltstack, `SA_ONSTACK`):

- Comparing slots between the two stacks is meaningless.
- If the alternate stack ranks "above" the thread stack, the handler's first push drops every entry of the interrupted code and reuses their indices.
- If the signal landed inside a return check, between its `slot` load and its `R'` load, the check then reads the handler's `R'` and reports a false violation.
- Even without a false violation, every live frame of the interrupted code has lost its shadow-stack entry: a silent downgrade to the table check.

**General fix:** all three parts come from the runtime's own events, and none recognizes a program.

1. **Make signal delivery a ring boundary.**
   - `__bincfi_sig_tramp`, which binCFI already runs at every delivery, pushes a *barrier* entry: slot 0 plus a marker in `R'`. That hides the interrupted entries from the handler, since every walk already stops at slot 0.
   - The `rt_sigreturn` hook, which binCFI already has, pops back to the barrier.
   - A handler that leaves by `siglongjmp` passes the barrier through `__bincfi_ij`, which then drops the handler's entries and the barrier together.
2. **Read an entry in one instruction.** A 16-byte `movdqu`/`movups` load into a register cannot be split by a signal. Compare from that copy. This alone removes the false positive, but not the downgrade.
3. **Order entries by stack, not by raw address.** Keep the stack's base, from `sigaltstack`/`clone`/the thread start, in the barrier. Then a comparison never crosses stacks.

### Class K: deployment tooling reports success for an incomplete store (C21), or accepts its own output as input (C23)

`prewarm` and its post-rewrite audit both learn a program's dependencies by asking `ld.so` to trace the program. When that trace fails, both treat it as "no dependencies": the store is incomplete, the audit sees nothing missing, and the first sign is exit 127 in production.

**General fix:**

- Resolve every program path to an absolute path before tracing. Use `os.path.abspath`: pathlib drops a leading `./`.
- Treat a failed trace (non-zero exit, or anything on stderr) as an error for that program.
- After a prewarm, verify by running the program under the loader's trace mode with the store applied, instead of re-deriving the dependency list the same way.
- Recognize binCFI's own output (its header or section) in `rewrite` and `prewarm`. For a copy, use the original it names, or refuse with "already a binCFI copy", and never file a copy under the original's key (C23).

### Class L: a strict shadow stack meets stack switches it does not follow (C22)

**Mechanism.** Since M5d, every call pushes a shadow entry and every return must match the top one, as under CET. binCFI follows the switches glibc and libgcc make (`longjmp`, `swapcontext`, `makecontext`, the C++ unwinder, signals) with its own copy of their CET logic. Any other code that loads `%rsp` with another stack's pointer and then returns on that stack returns to an address the shadow stack never saw, and the process stops. The rewriter finds these `%rsp` loads and warns ("N stack switches binCFI does not follow"), but it still writes the copy, and `-q` hides the warning.

**Who does this.** Go's runtime (switches between each thread's `g0` stack and goroutine stacks: `gogo`, `mcall`, `systemstack`, `morestack`), so every Go program. PHP fibers (Zend/asm `jump_fcontext`, taken from boost.context). Other users of boost.context or boost.fiber, folly fibers, Ruby's fiber switch, and similar hand-written coroutine switches.

**How this differs from hardware CET.** CET is enabled for a process only when the program and all its libraries carry the SHSTK property note. Go binaries carry none, so CET stays off for them; binCFI enforces strict returns regardless. Ubuntu's `php8.3` is marked `IBT, SHSTK` even though its fiber switch has no shadow-stack code, so PHP fibers would fail under hardware CET as well. The note alone is therefore not a reliable gate. The rewriter's own analysis is, because it found PHP's switch.

**General fixes** (keyed on what the instruction does, not on a library's code shape):

1. **Gate on the analysis (small change).** The rewriter already lists, per module, the `%rsp` loads it cannot follow. Record that in the copy. When a process loads such a module, returns after an unfollowed switch fall back to M5c's lenient handling (drop the mismatch, then check against the RET table), and the rewrite/load says so once. Every other process keeps the strict guarantee. Cost: processes with such modules get M5c-strength returns, which is what they had on tip.
2. **Follow every switch (full fix).** Instrument each unfollowed `%rsp` load: before the load, call the runtime with the outgoing and incoming stack pointers. The runtime records the outgoing stack's shadow position under the outgoing `%rsp`. On a switch to a `%rsp` it recorded, it restores that position. On a switch to a stack it has never seen (a new coroutine, entered without a call), it starts an empty shadow segment, and only that segment's first underflowing return is checked against the RET table. This is what CET-aware boost.context does by hand with `rdssp`/`rstorssp`, and what M5d already does for `makecontext`, generalized to any instruction that switches stacks. Hard cases: Go copies a goroutine's stack when it grows, so the recorded `%rsp` no longer matches and the lookup takes the never-seen path (degrades to the table check for that stack's old frames). A coroutine that is abandoned leaves its record behind; free records when the stack's memory is unmapped, as M5d does for `makecontext` regions.
3. **Not recommended:** recognizing `jump_fcontext`, `runtime.gogo` and similar by their instruction sequences. That breaks with each new compiler or library version.

## 3. Cases

Each case below gives the symptom, the repro, the observed results, the root cause, how general the cause is, the tip status, the general fix, and the rejected fixes.

### C01: nginx binary upgrade (`USR2`): the new master crashes

- **Repro:** `C01-nginx-usr2-env-scrub/repro.sh`.
- **Observed (snapshot):**
  - `new binary process … exited on signal 11`;
  - `binCFI: WARNING: not instrumented, CFI not enforced: libc.so.6` in error.log.
- **Workaround:** `env BINCFI_STORE; env BINCFI_UNINSTRUMENTED;` in nginx.conf makes it work.
- **Root cause:** nginx re-execs itself with an environment it builds itself (TZ, `NGINX=<fds>`, and only the variables named by `env` directives). The rewritten nginx then finds no store, loads original libraries, and faults at the first call into them (format 6).
- **Generality:** any program that re-execs itself or its children with a constructed environment (Class C).
- **Tip:** **fixed.** Followed children get `--bincfi-store`.
- **General fix:** Class C. The mode must travel too, which is what C11 c shows.

### C02: PostgreSQL JIT: a backend exit turns into a whole-cluster crash restart

- **Repro:** `C02-postgres-jit-crash-restart/repro.sh`. It uses the default `jit=on`, with `jit_above_cost` forced low.
- **Observed (snapshot and tip):**
  - `binCFI: denied: not instrumented: …/llvmjit.so`;
  - `server process … exited with exit code 127`;
  - the other session gets `terminating connection because of crash of another server process`;
  - new connections are refused for 1.0 s (tip, idle machine) to 15.3 s (snapshot, while MariaDB tests ran).
- **Root cause:**
  1. `llvmjit.so` pulls in libLLVM-17 (123 MB), which the docs list as beyond the rewriter.
  2. Deny exits inside `dlopen` (Class D).
  3. The postmaster treats any abnormal backend exit as possible shared-memory corruption, so it restarts the cluster.
  4. Even rewritten, LLVM's ORC JIT needs executable memory (Class A1).
- **Likelihood:** high. JIT has been on by default since PostgreSQL 12, and Debian/Ubuntu ship llvmjit. With `jit=off`, every suite passed.
- **General fix:**
  - S-D: dlopen fails, PostgreSQL logs "JIT unavailable" and continues.
  - S-A1 for the JIT code itself.
  - Class G, so that libLLVM can be rewritten.
- **Rejected:** special-casing `llvmjit.so`.

### C03: HAProxy: any regex makes the configuration invalid

- **Repro:** `C03-haproxy-pcre2-jit/repro.sh`.
- **Observed (both builds):**
  - deny: `regex '^/api/v[0-9]+/' jit compilation failed` → "Error(s) found in configuration file".
  - warn: the config check passes, then the first matching request crashes with SIGSEGV (exit 139).
- **Root cause:** Ubuntu builds HAProxy with `USE_PCRE2_JIT`, and HAProxy treats a failed `pcre2_jit_compile` as a fatal configuration error. The warn-mode crash is the A1 return-address mechanism described in §2 (fault right after `call *%rsi` in libpcre2's original text).
- **Scale:** 17 of HAProxy's own reg-tests fail for this reason alone; 24 fail versus 7 on the original.
- **General fix:** S-A1. S-A1-lite would be enough for PCRE2, with a few transitions per match.
- **Rejected:** patching HAProxy's error handling, or pattern-matching PCRE2's JIT entry.

### C04: PHP PCRE: the JIT is denied; the fallback works but is noisy and slow

- **Repro:** `C04-php-pcre-jit-denied/repro.sh`.
- **Observed:** on the first `preg_*` in every process:
  - binCFI's line plus PHP's warning `Allocation of JIT memory failed, PCRE JIT will be disabled` (in PHP-FPM, one log line per worker);
  - results are correct;
  - 200k route matches take 0.343 s protected with the interpreter (snapshot; 0.305 s on the tip), against 0.050 s for the original's interpreter and 0.023 s for the original's JIT.

  So binCFI's overhead on the PCRE2 interpreter alone is about 6–7×.
- **In the PHP test suite** (12,553 tests; snapshot), PHP's documented behaviour holds: 335 tests differ only by this warning.
- **General fix:** S-A1 to keep the JIT. Separately, the interpreter overhead (indirect-jump-heavy code) is a performance issue; see the report.
- **Workaround:** `pcre.jit=0`.

### C05: PHP opcache JIT: SIGABRT

- **Repro:** `C05-php-opcache-jit-abort/repro.sh`. The script is a file because opcache does not compile `-r` code, and the repro sets `file_update_protection=0`.
- **Observed (both builds):**
  - `mprotect() failed [13] Permission denied` five times;
  - `binCFI: CFI violation: ijmp at … to …`;
  - SIGABRT.
- **Where the jump lands:** gdb shows the target inside opcache's shared memory (`/dev/zero (deleted)`, rw-s), which is the non-executable JIT buffer.
- **Root cause:** opcache does not disable the JIT when `mprotect` fails, so the VM dispatches into the buffer anyway. binCFI correctly reports a jump to a non-code address.
- **Scale:** 357 PHP tests (354 of them in `opcache/tests/jit`).
- **Likelihood:** medium. The JIT is opt-in in PHP 8.3, but common in tuning guides.
- **General fix:** S-A1. With deny, the outcome depends on the application's error handling, which binCFI cannot control.

### C06: crash diagnostics, debuggers and profilers

- **Repro:** `C06-redis-crash-backtrace/repro.sh`. It uses Redis's watchdog (`debug sleep` with `watchdog-period`) and `DEBUG SEGFAULT` under gdb, then inspects the rewritten file.
- **Observed on the snapshot:**
  - The watchdog trace stops at the signal frame (`libc.so.6(+0x30f865)`, a translated address).
  - gdb `bt` shows `?? ()` and garbage frames.
  - Redis's own test "Server is able to generate a stack trace" fails.
- **Observed on the tip:**
  - The watchdog trace is complete. The top frame is still an unnamed translated libc address.
  - gdb `bt` is still `?? ()`.
  - Unwind info is in `.bincfi.eh_frame`, and no FUNC symbol covers `.bincfi.text`.
- **Root cause:** translated code has no standard unwind/symbol artifacts. The tip added unwind tables under a non-standard name, and still no symbols.
- **Likelihood:** high for operations: crash triage, `perf top`, continuous profiling, Sentry/breakpad.
- **General fix:** Class E.
- **In-process sampling profilers and crash handlers** (`src/pcsample.c`, added to the repro):
  - The test is a SIGPROF handler that records `uc_mcontext.gregs[REG_RIP]`, the way gperftools' CPU profiler, pprof-style profilers and crash reporters do, and then names each PC with `dladdr()`.
  - Original: 400 of 400 samples are named, all `hot_loop`. Protected, on both builds: **0 of 400 named**. `dladdr` finds the module, but no symbol covers `.bincfi.text`.
  - Such profiles and crash reports are useless.
  - This is the designed behaviour (syscalls.md B1: "the interrupted RIP in a signal frame: the translated address"). It still needs the Class E fix: symbols for `.bincfi.text`, or an R′→R map that profilers can use.

### C07: Node.js (V8)

- **Repro:** `C07-node-v8/repro.sh`. Node's JS library is at `/usr/share/nodejs`; my `ns.sh` overlays the extracted copy there in a private user+mount namespace.
- **Observed (both builds):**
  - default: `denied: executable memory`, then `# Fatal javascript OOM in MemoryChunk allocation failed during deserialization`. That message is misleading for an operator.
  - `--jitless` (no code generation at all): `binCFI: CFI violation: icall at … to libnode+0xc7e500` (JSEntry).
- **Root cause:** (a) is Class A1. (b) is Class B2 (computed code address); the tip analysis shows libnode has 0 gaps.
- **General fix:** S-A1 for the JIT. Function-entry evidence for `--jitless`.
- **Rejected:** parsing V8's embedded-blob tables.

### C08: OpenJDK HotSpot

- **Repro:** `C08-openjdk-hotspot/repro.sh`.
- **Observed (both builds):**
  - deny, even with `-Xint`: `Failed to mark memory page as executable`. HotSpot generates its template interpreter and stubs at start-up.
  - warn: SIGSEGV during VM initialization.
- **General fix:** S-A1.
- **Affected:** Kafka, Elasticsearch, Cassandra, Spark and every other JVM service.

### C09: Go: false CFI violation at start-up

- **Repro:** `C09-go-disasm-gap/repro.sh`. It builds two minimal Go 1.22 programs that differ only in `import "crypto/sha256"`.
- **Observed (both builds):**
  - The plain program works protected.
  - The crypto one fails: `icall at 0x444266 (runtime.doInit1) to 0x47a940 (syscall.init)`.
  - `bincfi analyze` shows a gap from `crypto/internal/boring/sig.StandardCrypto` (`jmp +0x1d` over data) **to the end of `.text`**.
  - Larger programs show the same thing:
    - gosmall net/http (static, cgo and PIE builds): a 1.6 MB gap out of 2.2 MB of text;
    - etcd 3.4.30: 8.3 MB out of 10.5 MB;
    - containerd and ctr: the rewrite didn't finish (C10).
- **Root cause:** Class B1 (anchor starvation plus "gap until the next anchor").
- **Likelihood:** every Go service, since `net/http`/TLS links `crypto`.
- **Prototype results:**
  - Medium and weak anchors make both the unstripped and the stripped small programs run.
  - The PIE service then hits the synthetic-return case (Class B3): `ret at main.main.gowrap1 to runtime.goexit+1`.
  - The static service keeps cascade gaps. That needs the re-blame step inside the sweep, not a wrapper.
- **General fix:** Class B1 and B3.
- **Rejected:** a marker-byte pattern, pclntab parsing (Go-version-specific), and `goexit` special cases.

### C10: rewriter memory and time on large binaries

- **Repro:** `C10-rewriter-memory-large-binaries/repro.sh` (heavy). It caps address space with `prlimit`, defaulting to 11 GB.
- **Measured:**
  - Snapshot: the numbers in Class G, from the main investigation, uncapped.
  - Tip, `output-tip.txt`, under an 11 GB address-space cap:

    | Binary | Time | Peak RSS | Result |
    |---|---|---|---|
    | redis-server (1.3 MB `.text`) | 12 s | 0.44 GB | ok |
    | mariadbd (10.4 MB `.text`) | 99 s | 3.0 GB | ok |
    | etcd (10.0 MB `.text`, 80% of it a gap, C09) | 53 s | 5.75 GB | ok |
    | containerd (19.2 MB `.text`) | 93 s | 11.5 GB | **fails** at the cap |

  - The tip's rewriter is faster than the snapshot's on containerd (the snapshot had not finished after 13 min). Its memory still grows at about 0.6 GB per MB of `.text`, so a 16 GB host cannot rewrite a 20 MB-text Go binary.
- **General fix:** Class G.

### C11: children started with their own environment

- **Repro:** `C11-custom-env-children/repro.sh`.
- **Observed on the snapshot:**
  - (a) `env -i php.cfi`: SIGSEGV.
  - (a′) PHP `proc_open([...], ..., ['APP_ENV'=>'prod'])`: the child exits with 139.
  - (b) Python `subprocess.run(..., env={'PATH':...})`: the child gets SIGSEGV (−11).
  - (c) the same child: SIGSEGV.
- **Observed on the tip:**
  - (a) still SIGSEGV. A rewritten program started directly with no `HOME`/`BINCFI_STORE` has no way to find the store; this is documented.
  - (a′) and (b) **work**.
  - (c) the child runs in **warn**: `RWX mapping ALLOWED`. With the inherited environment, the same child gets `Permission denied`.
- **Root cause:** Class C.
- **Security impact (tip):** benign environment scrubbing silently disables deny's executable-memory refusal and turns library misses into crashes later.
- **General fix:** Class C.

### C12: binCFI warnings in captured stderr

- **Repro:** `C12-warnings-in-child-stderr/repro.sh`.
- **Observed:**
  - Python `check_output(["date", ...], stderr=STDOUT)` returns `'binCFI: WARNING: exec not followed, CFI not enforced: /usr/bin/date (not in the store)\n1970\n'` on both builds.
  - PHP `shell_exec("date ... 2>&1")` returned the warning as part of its result on the snapshot. On the tip, `/bin/sh` wasn't in its store, so the warning went to the terminal instead.
- **Scale:** 31 PHP tests fail on this alone.
- **General fix:** Class F.

### C13: dlopen store miss = process exit

- **Repro:** `C13-dlopen-miss-kills-process/repro.sh`.
- **Observed (both builds):**
  - Python `ctypes.CDLL(plugin)` inside `try/except OSError` → `exit 127`. A plugin that doesn't exist is still reported normally.
  - PHP `iconv(..., "IBM850", ...)`: glibc's gconv module isn't in the store → exit 127.
- **Root cause:** Class D.
- **Generality:** anything that loads modules by name at run time.
- **General fix:** Class D, plus S-A2.
- **Also seen in CPython (tip):** `test_ctypes` probes optional libraries the usual way, `try: CDLL(find_library("GL")) except OSError: skip`. The library is installed, so the original loads it. Under binCFI, because it isn't in the store, the probe exits the whole interpreter with 127 (`binCFI: denied: not instrumented: /lib/x86_64-linux-gnu/libGL.so.1`) instead of loading it or raising `OSError`. Python libraries commonly probe optional native libraries this way (ctypes, cffi `dlopen`).

### C14: Varnish

- **Repro:** `C14-varnish-vcl-dlopen/repro.sh`.
- **Since binCFI 0.4.0:** runs in wait mode when varnishd has one user (`bce cover <v> varnish`, 2026-12-30). Deny and warn still fail as below, by design. Wait mode still fails with the unix jail of Ubuntu's service (root + `vcache`): the VCL test-load runs as another user, which cannot reach root's `bincfid`.
- **Observed (both builds):**
  - deny: `binCFI: denied: not instrumented: vcl_boot…/vgc.so`, then "Running dlopen failed, exited with 127" and "VCL compilation failed". varnishd exits with 255.
  - warn: the dlopen test process gets SIGSEGV.
  - The compiler's stderr also shows binCFI's "exec not followed" warnings (C12).
- **Root cause:** Class A2.
- **General fix:** S-A2.

### C15: numpy (AVX-512 FP16)

- **Repro:** `C15-numpy-avx512fp16/repro.sh`.
- **Observed (both builds):**
  - The rewrite fails with `strong anchor 0x7dddd0 does not decode`.
  - capstone 5.0.7 decodes AVX-512F but not FP16 (`vmovw`, `vcomish`, `vaddph`). The module has 1418 such instructions.
  - `import numpy` under protection → exit 127.
- **Root cause:** Class B4. Even on CPUs without FP16 the code is present, because numpy selects it at run time.
- **Generality:** every pandas/scipy/scikit-learn service. More generally, any library with newer-ISA code paths (AVX10, APX, AMX).
- **General fix:** Class B4.

### C16: `LD_PRELOAD` of a library that isn't in the store

- **Repro:** `C16-ld-preload-agent/repro.sh`. It builds a tiny `getpid` shim, the way APM/tracing agents hook libc.
- **Observed (both builds):** `binCFI: denied: not instrumented: …/libagent.so`, exit 127. After `bincfi prewarm --manifest <preload>`, it works.
- **Root cause:** prewarm follows `DT_NEEDED` and manifests but not `LD_PRELOAD` or `/etc/ld.so.preload`. A miss at start-up is fatal.
- **Generality:** OpenTelemetry/APM injectors, jemalloc/tcmalloc preloads, libfaketime, Datadog's injector.
- **General fix:** S-A2 (rewrite at load), and have prewarm read the preload sources.

### C17: shadow-stack reservation under resource limits

- **Repro:** `C17-shadow-stack-rlimits/repro.sh`.
- **Observed (both builds):** with `ulimit -s unlimited; ulimit -v 8000000`, the protected process prints `binCFI: cannot map a shadow stack for a thread`. The original runs 64 sequential and 16 concurrent threads.
- **Not tested** (needs root): `vm.overcommit_memory=2`, where strict accounting ignores `MAP_NORESERVE`.
- **General fix:** Class H.

### C18: signals on a sigaltstack: false shadow-stack violation

- **Repro:** `C18-signal-stress-shadow-stack/repro.sh`.
  - Part 1: a C program, `src/altstack_race.c`, with its alternate stack placed so that it ranks "above" or "below" the thread stack, which makes the run deterministic.
  - Part 2: CPython 3.12 with faulthandler, running `test_signal`'s StressTest loop (`src/cpython_stress.py`).
  - Part 3: a 1 kHz SIGPROF sampling profiler in CPython (`src/cpython_profiler.py`).
  - Each Python run prints how its alternate stack ranked.
- **Observed (snapshot and tip alike):**
  - C program, "above": exit 134 at once, every time; for example `CFI violation: ret (return address changed; shadow stack) at 0x…5c9 to 0x…38c`.
  - C program, "below": runs the full 6 s with about 600k signals.
  - CPython: every "ABOVE" run aborts, and every "below" run passes. All 21 recorded runs agree (tip 10, snapshot 11), as did 10 earlier manual runs. Which one a launch gets is decided by ASLR; about half of launches are "above".
  - With the 1 kHz profiler, the abort comes within 0–1.6 s, after at most 400 samples.
  - A run that exits 3 is the C program's own guard, which declines a thread stack too close to an int32 extreme to place the alternate stack reliably.
  - The original program passes every variant.
- **Found by:** the CPython test suite on the tip. `test_signal` (`test_stress_delivery_dependent`) aborts on every run in isolation; the full run lost the test_signal worker to SIGABRT.
- **Analysis:**
  - Under gdb, at the abort the ring is empty (`top=0`), and the three entries just above it are popped handler frames.
  - The reported return addresses are all legitimate: each is the instruction after the call that made the frame. So the program did nothing wrong; the ring's state was wrong.
  - The mechanism is the one in Class J. Code: tip `src/bincfi/runtime/lookup.s` lines 220–226, where `slot` is read in one load and `R'` and `R'−R` in later ones, and lines 288–297, the push's drop loop with its signed 32-bit order.
- **Generality:**
  - Every program that handles asynchronous signals on an alternate stack.
  - CPython installs *every* handler with `SA_ONSTACK` (since 3.10). Its main thread has an alternate stack whenever faulthandler is on, which pytest enables by default.
  - Go runs all signal handling on alternate stacks.
  - Crash reporters (breakpad, crashpad, abseil's failure handler) and Rust's stack-overflow handler use alternate stacks for fatal signals. There the effect is a false violation instead of a crash report.
  - The rate scales with the signal rate: profilers, `setitimer` timeouts, `SIGCHLD` storms.
- **Security note:** even when nothing aborts ("below", or a signal outside the window), a handler on an alternate stack ranked "above" erases the interrupted thread's shadow-stack entries. The frames that were live at the signal are then checked by the table only, and nothing reports it.
- **General fix:** Class J.
- **Rejected:** a special case for faulthandler or for CPython's handler. It would not cover other programs, and it leaves the silent downgrade.

### C19: CPython perf trampolines

- **Repro:** `C19-cpython-perf-trampoline/repro.sh`.
- **Observed (both builds):**
  - `python3.12 -X perf` and `PYTHONPERFSUPPORT=1` both print `binCFI: denied: executable memory outside any module`, then `Fatal Python error: init_interp_main: can't initialize the perf trampoline`, and exit 1.
  - Calling `sys.activate_stack_trampoline("perf")` at run time prints a `PermissionError` and raises `SystemError: … returned NULL without setting an exception`.
  - The original program works.
- **Root cause:** Class A1. CPython 3.12+ copies a small trampoline into new executable memory for each code object, so that `perf` sees Python frames. It is not a JIT, but it is still code written at run time. The `SystemError` is CPython's own error-path bug, which binCFI's `EACCES` exposes.
- **Generality:** Python services profiled in production with `perf`, a documented CPython feature since 3.12. Any runtime that emits profiling or unwinding trampolines behaves the same.
- **General fix:** S-A1. The trampoline is a fixed template copied many times, so an "attest and translate on first execution" DBT path covers it with no CPython-specific knowledge.

### C20: library upgrades: every protected program stops until the store is refreshed

- **Repro:** `C20-library-upgrade-store-miss/repro.sh`. It is root-free: a private library is "upgraded" in place under a protected program.
- **Observed for real (2026-12-24, both builds):**
  - Unattended apt upgraded glibc from 2.39-0ubuntu8.13 to 8.14 at 06:37 (`/var/log/dpkg.log`).
  - Every protected binary then failed at start-up with `binCFI: denied: the binCFI loader is stale (made from another build than /lib64/ld-linux-x86-64.so.2)`, exit 127.
  - After `bincfi install-loader` (what binCFI's apt hook does), they still failed: `binCFI: denied: not instrumented: /lib/x86_64-linux-gnu/libm.so.6`, exit 127.
  - They worked again only after a full re-prewarm. That took 24 s (tip, 41 binaries) and 80 s (snapshot, 45 binaries) on this machine (`~/bincfi-eval/bce refresh <variant>`).
- **Observed in the repro (snapshot and tip):** library 1.0 runs. After the upgrade to 1.1 (new build-id), the program exits 127 with `denied: not instrumented: …/libdemo.so.1`. After `bincfi prewarm`, it runs and prints 1.1.
- **Design check:** this is documented as an accepted limitation (design.md:96, usage.md:305, "Run `bincfi prewarm` again for your programs after an upgrade"). Re-prewarming after upgrades is a planned item (design.md:475). The apt hook (usage.md:55–79) "follows glibc only" and refreshes the loader, not the store. The docs do not say that, even with the hook installed, a glibc update still stops every protected program in deny mode until a re-prewarm.
- **Generality:** any package upgrade of any library, not only glibc. Running processes keep working. Every restart, crash-restart, `exec` or cron job after the upgrade fails. Ubuntu's needrestart restarts services right after an upgrade, which turns the upgrade into an outage of every protected service.
- **General fix:** make the upgrade hook refresh the store, not only the loader, before services restart.
  - The store knows the source path of every entry. A post-upgrade step compares each recorded path's current build-id with the store's, and rewrites the ones that changed.
  - It is package-manager independent if it is also run by `bincfi watch` (inotify on library directories) or a systemd path unit.
  - On apt, order it before needrestart: hooks run in file order, `80bincfi-loader` before `99needrestart`.
  - Until then, `deny` needs a documented operational step after every upgrade.

### C21: `rewrite`/`prewarm` of a program named without a directory silently skips its dependencies

- **Repro:** `C21-bare-name-prewarm/repro.sh` (redis-cli, fresh store).
- **Observed (snapshot and tip):**
  - `cd /usr/bin && bincfi rewrite redis-cli -o X --prewarm -q` exits 0 and prints nothing.
  - X exits 127: `binCFI: denied: not instrumented: /lib/x86_64-linux-gnu/libatomic.so.1`.
  - The same happens with `./redis-cli`.
  - The same program given by absolute path works.
- **Root cause:**
  - `deploy.dependencies()` (deploy.py:142) runs the system `ld.so` with `LD_TRACE_LOADED_OBJECTS=1` on the program path as given.
  - `ld.so` looks up a name without a slash on the library search path (`redis-cli: cannot open shared object file`, exit 127). `dependencies()` reads only stdout and returns an empty list.
  - `pathlib.Path("./redis-cli")` is `redis-cli`, so `./` does not help.
  - The base set (libc and the loader's own needs) is always prewarmed. That is why the documented demo (usage.md:255, `bincfi rewrite demo -o demo.cfi --prewarm -q`), which needs only libc, works.
  - The post-rewrite audit that should warn "not in the store" (cli.py:88–101) uses the same `dependencies()`, so it stays silent.
- **Generality:** every program with dependencies beyond libc, rewritten or prewarmed from its own directory. Scripts that `cd` into an install tree and loop over file names are a typical case. In the main investigation every path was absolute, so it was never hit.
- **General fix:** see Class K: absolute paths, fail on a failed trace, and verify instead of re-deriving.

### C22: a strict shadow stack stops programs that switch stacks with their own code (M5d)

- **Repro:** `C22-unfollowed-stack-switch/repro.sh`. A three-line PHP fiber script, and the plain Go program from C09 (no crypto).
- **Observed on m5d (`2fe96d9`):**
  ```
  PHP 8.3 fiber:  original : suspended resumed with ok fiber done
                  protected: binCFI: CFI violation: ret (return address changed; shadow stack) at 0x625231e4ee95 to 0x625231e4f4aa [exit 134]
                  rewrite of php8.3: WARNING: 1 stack switches binCFI does not follow (first at 0x2b01a2): a return after one is a violation
  plain Go:       rewrite: WARNING: 9 stack switches binCFI does not follow (first at 0x45f5ec): a return after one is a violation
                  original : hello 1 3
                  protected: binCFI: CFI violation: ret (return address changed; shadow stack) at 0x435ef3 to 0x40685f [exit 134]
                    violation: runtime.gopark (proc.go:403) -> runtime.chanrecv (chan.go:586)
  ```
  On snap (`4c74ccc`) both programs run and the rewrite prints no warning. In php-src's tests on m5d, 89 tests fail this way: all of `Zend/tests/fibers` (70), `ext/reflection` ReflectionFiber (7), and `Zend/tests/gh9916-*` (fibers in destructors).
- **Root cause:**
  - PHP: `jump_fcontext` (Zend/asm, from boost.context) saves registers, then `mov %rdi,%rsp` at 0x2b01a2 switches to the fiber's stack and returns there. That return goes to an address pushed on another stack, which M5d's shadow stack does not track.
  - Go: `runtime.gopark` calls `mcall`, which switches to the thread's `g0` stack. The goroutine later resumes through `runtime.gogo`, which loads the goroutine's saved `%rsp` and jumps. `gopark`'s return into `chanrecv` is then checked against a shadow stack that has followed neither switch. It happens in runtime start-up (`gcenable` waits on a channel), before `main` runs.
  - M5d documents this (usage.md section 9: "stack switches outside glibc and libgcc ... Go's runtime ... stops at a violation if it runs, as under CET"). The rewriter warns, but writes the copy anyway, and `-q` hides the warning.
- **Generality:** every Go program, whatever it imports; PHP code that uses `Fiber` (PHP 8.1+ async libraries are built on it); boost.context/boost.fiber users, and other coroutine libraries with their own switch. Before M5d, C09 hit only Go programs that link `crypto/*`.
- **General fix:** see Class L. Use the rewriter's own list of unfollowed `%rsp` loads, either to fall back to M5c's handling in the processes that have them, or, better, to instrument those loads so the runtime switches shadow stacks with them.

### C23: `prewarm` of a binCFI copy files a rewrite of the copy under the original's key

- **Repro:** `C23-prewarm-of-a-copy/repro.sh`. It rewrites `psql` and `pg_test_timing` to copies, then prewarms the copies into a fresh store.
- **Observed:**
  ```
  m5d:  rewritten   $T/psql.cfi            failed  $T/pg_test_timing.cfi  unsupported return (iretd): 0x9469: iretd
  snap: rewritten   $T/psql.cfi            rewritten $T/pg_test_timing.cfi
  both: original 790104 bytes, copy 2458016 bytes, store entry 4133936 bytes (store entry for psql's build-id)
  ```
  The original, run from the store, still worked in the checks made here (`psql --version`; the PHP test suite does not run it).
- **Root cause:** a copy keeps the original's build-id (the store key), and `rewrite`/`prewarm` do not recognize binCFI's own output. The copy is disassembled again, including binCFI's added code and layout. On m5d the new check for far returns (`retf`, `iretd`) refuses 3 of PostgreSQL's 36 copies, at addresses where the copy's own bytes decode that way.
- **Found by:** this evaluation's build script, which prewarmed the copies (`pw ... "$PG_CFI_BIN"/*`). It now passes the originals. The doubled entries cost build time and store space (store 990 MB before cleanup, 953 MB after); no test result depended on them.
- **General fix:** see Class K: recognize copies and map them back to their original, or refuse them.

### C24: a jump table whose base GCC keeps in a caller-saved register across a call (-fipa-ra) is not recognized

- **Repro:** `C24-jump-table-ipa-ra/repro.sh`. It compiles `jt.c` (30 lines: a loop over variable-length
  records, `switch (c->type)` on a 16-bit field) with GCC 13 `-O2 -fcf-protection`, rewrites it, and runs each record
  type; then it rewrites Ubuntu 24.04's libXi 1.8.1 and shows how site 0x6504 is checked.
- **Observed (m14):**
  ```
  0x132b  ijmp   CALL, then RET   evidence: entry height, notrack
  type 0: original 472 | protected: binCFI: CFI violation: ijmp at 0x59e906a6c32b to 0x59e906a6c330 [exit 134]
  libXi:  0x6504  ijmp   CALL, then RET   evidence: notrack
  ```
  In `bce cover m14 gedit` every scenario stops the same way, at start-up: `CFI violation: ijmp at …b504 to …b570`
  (libXi + 0x6504 to + 0x6570, case 1 of a 10-entry table at 0x10230; module found from `/proc/PID/maps` under gdb).
- **Root cause:** the dispatch is `cmpw $0x9,(%rdi); ja; movzwl (%rdi),%eax; movslq (%r9,%rax,4),%rax; add %r9,%rax;
  notrack jmp *%rax`, with `lea table(%rip),%r9` earlier and a `call` in between (jt.c: `check(c)`; libXi: `call
  0x38a0` at 0x64eb, a function that never references %r9). GCC's interprocedural register allocation
  (`-fipa-ra`, default at -O2) knows the callee leaves %r9 alone and keeps the base there. The walk models every
  call as clobbering all caller-saved registers, so the base becomes unknown; it does find the bound (10). The
  repro's control build with `-fno-ipa-ra` puts the base in callee-saved %r13 and is recognized (`jtab`, runs).
  (Corrected 2026-12-25: the first version of this entry blamed the memory-operand bound and the loop.) Class B5.
- **Generality:** GCC emits this whenever a call to a small local (static or hidden) function lies between the base's `lea` and the dispatch, and register pressure favours a caller-saved register. libXi's runs at every GTK 3
  start-up on X11: gedit (4 of 4 scenarios) and evince (its 3 GUI scenarios; the thumbnailer, no GUI, passes)
  stopped there. GIMP 2.10's GTK 2 GUI ran its whole scenario without reaching it, and the Qt programs (okular,
  LyX, Wireshark) do not use libXi (Qt speaks XInput through xcb). 2903 unrecognized `notrack` jumps in the cover
  apps' modules (Class B5) are further candidates; each fails only when it runs.
- **No workaround:** the documented remedy for a false violation at a jump (usage.md section 7, `bincfi override add
  LIB SITE` or `rewrite --relax SITE`) lets the site accept "either class" (CALL or RET), and case labels are
  neither: the relaxed copy stops at the same violation (shown by the repro). Only leaving the module unprotected
  avoids it.
- **General fix:** Class B5 (callee clobber summaries; issue draft and plan: ~/bincfi-eval/issues/C24.md); and a relax that, for a site the analysis could not label, also accepts any instruction
  start inside the site's own function (`.eh_frame` range), so users have a remedy.

### C25: retpoline thunks are taken for a changed return address

- **Repro:** `C25-retpoline-thunks/repro.sh`. It builds `rp.c` (one function-pointer call) plain, with clang
  `-mretpoline` and with GCC `-mindirect-branch=thunk`, rewrites and runs each; then runs the clang-built OpenSSH's
  `ssh-keygen` (from `lib/build-openssh-clang.sh`).
- **Observed:**
  ```
  m14:  rp-plain 49 | rp-clang: CFI violation: ret (return address changed; shadow stack) [exit 134] | rp-gcc: the same
  snap: rp-plain 49 | rp-clang 49 | rp-gcc: CFI violation: ret (return address changed; shadow stack) [exit 134]
  both: clang-built ssh-keygen -t ed25519 (40 calls through __llvm_retpoline_r11): CFI violation at its first one
  ```
  `bce cover m14 sshclang`: login, scp (SFTP and legacy), sftp and ssh-keygen all stop this way.
- **Root cause:** a retpoline thunk is `call 1f` (pushes a return address into its own speculation trap), then at
  `1:` replaces that return address on the stack with the target (`mov %reg,(%rsp)`) and `ret`s to it: a jump done
  with a `ret`, which a shadow stack (binCFI's, or CET's) refuses by design.
- **Generality:** OpenSSH's configure turns on `-mretpoline` with clang (`-Wl,-z,retpolineplt` too when the linker
  has it); hardened builds that mitigate Spectre v2 in user space. Ubuntu's GCC-built OpenSSH does not use it
  (the light `ssh` app passes).
- **General fix:** recognize the two thunk shapes structurally (a call to the next-but-trap, `mov REG,(%rsp); ret`)
  and treat each call to a thunk as `call *REG` (checked as an indirect call; the thunk itself becomes dead code), or
  translate thunk calls back to plain indirect calls when rewriting. Kept apart as a special case (cases.md). Plan (issues/C25.md): replace each recognized thunk body with an icall check whose translation the thunk's own raw `call`/`ret` then jumps to; this keeps the retpoline, at binCFI's usual icall overhead (measured: retpoline 9.7 ns/call original; a binCFI checked jump 17 ns; a checked icall 4.7 ns).

