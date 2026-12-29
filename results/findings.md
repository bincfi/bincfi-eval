# binCFI independent evaluation: running log (snapshot 4c74ccc)

## nginx 1.24.0 (Ubuntu 24.04 build) + 10 dynamic modules (stream, mail, perl, xslt, image_filter, geoip, geoip2, echo, headers-more)
- Rewrite: nginx 207k instructions, 22 s; modules + deps 40 libs, 10 s parallel. libstdc++/libxml2/libperl rewritten fine.
- nginx-tests (official suite, revision a551a29, matching 1.24): 453 files, 5115 subtests. ORIGINAL vs PROTECTED (deny mode): identical. 3 files fail in both (environment).
- Load (wrk, 4 workers, same host; single run, indicative): see work/nginx/load/{orig,cfi}.txt
- Content checks (http, https, gzip, h2, proxy, cache, regex): identical md5.
- HUP reload x5 under load: OK. USR1 reopen: OK.
- **FAIL: USR2 binary upgrade**: new master crashes SIGSEGV. nginx passes only `env`-listed variables to the new binary; BINCFI_STORE/BINCFI_UNINSTRUMENTED/HOME dropped -> loader: no store, default warn mode -> original libs loaded -> segfault at first cross-module transfer. Confirmed: adding `env BINCFI_STORE; env BINCFI_UNINSTRUMENTED;` fixes it. Root cause = design §8.3 (cleared env) applied to self re-exec; default store location under $HOME makes it unavoidable without config change.

## PostgreSQL 16.16 (Ubuntu build), 33 binaries + 83 extension/encoding modules rewritten (161 modules, 43 s)
- initdb (bootstrap), pg_ctl, postmaster, all backends protected (deny mode).
- **jit=off**: regression suite (parallel_schedule) 224/224 pass on both; isolation suite 127/127 both; 31 contrib modules' regression tests identical (postgres_fdw/dblink fail in both: env).
- **FAIL (high): default jit=on**. Any query above jit_above_cost makes the backend dlopen llvmjit.so (-> libLLVM-17, 123 MB). Not in store -> deny: backend exit_group(127) -> postmaster: "server process exited with exit code 127; terminating any other active server processes" -> all sessions killed, crash recovery. Seen naturally in the regression suite with default settings; reproduced with jit_above_cost=0 (other session: "terminating connection because of crash of another server process"). Same mechanism for ANY module dlopen'ed that the store lacks (seen with regress autoinc.so): deny = process exit, not dlopen() failure.
- Even with libLLVM rewritten, LLVM JIT emits code into PROT_EXEC memory -> deny refuses (EACCES); warn mode lets it run but JIT code returning into rewritten code faults (design). => binCFI requires jit=off for PostgreSQL.

## Redis 7.0.15 (Ubuntu build, jemalloc, embedded Lua), redis-server/cli/benchmark protected
- Official test suite (./runtest --clients 16, all units: replication, AOF/RDB fork, Lua, functions, cluster, client eviction, corrupt-dump fuzzer, TLS off): ORIGINAL 0 err; PROTECTED 1 err of ~2860.
- The failure: integration/logging "Server is able to generate a stack trace": watchdog SIGALRM handler's backtrace() stops at the signal frame; EIP printed is a binCFI-segment address (libc.so.6(+0x30f865), beyond original text), not symbolizable. Crash reports on SIGSEGV/SIGABRT are still generated but useless for post-mortem. Matches documented limitation (usage.md §9, unwinding out of a signal handler; fix planned M5d).

## memcached 1.6.24 (Ubuntu build)
- Official test suite (prove t/, 95 files, ~175k subtests): identical failure set on original and protected (expirations.t timing; issue_67.t needs debug build). 

## HAProxy 2.8.30 (Ubuntu build: OpenSSL, Lua 5.4, PCRE2 JIT)
- Official reg-tests via VTest (203 tests): original 7 fail/18 skip/178 pass; protected 24 fail/18 skip/161 pass.
- **All 17 extra failures: PCRE2 JIT.** Deny mode refuses executable memory -> HAProxy treats "regex jit compilation failed" as a fatal config error and refuses to start for any config with a regex (-m reg, regsub, map_regm, http-check expect rstring, ...). Warn mode: JIT allowed, then SIGSEGV (JIT code returns into rewritten code). No runtime switch for PCRE JIT in HAProxy (compile-time USE_PCRE2_JIT). Docs' claim "most JITs fall back to an interpreter, as pcre2 does" depends on the application; HAProxy does not.

## Node.js 18.19 (Ubuntu build, libnode.so.109 48 MB)
- Rewrite: libnode 2m41s, 7.2 GB peak RSS (prewarm).
- Default (JIT) deny: "denied: executable memory" -> V8 fatal at start. Node cannot start.
- --jitless deny (no runtime code generation): **false CFI violation at start-up**: icall in libnode to 0xc7e500 = a V8 embedded builtin (JSEntry trampoline: push rbp; mov rsp,rbp; push $2 [ENTRY frame marker]) inside .text. V8 computes builtin entry points as embedded_blob_code + offset from a data table (Builtins entry table), invisible to binCFI's CK/CC target discovery. => V8-based runtimes are incompatible regardless of JIT setting.

## OpenJDK 21 (Ubuntu build; libjvm 27 MB): prewarm 41 modules, 1m58s, 4.0 GB peak
- deny: "Failed to mark memory page as executable" at VM init, with or without -Xint (template interpreter/stubs are generated code). warn: SIGSEGV in VM init. JVM incompatible (as documented: JIT unsupported). => Kafka, Elasticsearch, Cassandra, etc. out of scope.

## Go: etcd 3.4.30 (Ubuntu build, non-PIE, cgo-linked, stripped)
- Rewrite: 40 s, 5.75 GB peak RSS. Only 344k instructions decoded out of 10.5 MB .text (Go code has no .eh_frame; reached via pointers in Go metadata).
- **Start-up: false CFI violation** "icall at 0x451886 (runtime.doInit1) to 0x84b220 (runtime/metrics.init.0)" before main: package init functions are called through pointers in Go's inittask tables (absolute addresses in data, non-PIE, no relocations), which binCFI's target discovery does not cover. etcd cannot start. (symbolized with go tool addr2line)

## Go (etcd 3.4.30 non-PIE, containerd/ctr PIE, own gosmall go1.22 static/cgo/PIE)
- ALL Go builds: false CFI violation at startup, `runtime.doInit1` icall -> `<pkg>.init.0`.
- ROOT CAUSE (from `bincfi analyze --json`): disassembly gap. `crypto/internal/boring/sig.StandardCrypto`
  (sig_amd64.s) is a marker: `jmp +0x1d` over raw data bytes, ending with ret. The sweep sees a
  "branch into an instruction at 0x49563f" and makes a gap from there "to the next known target or
  anchor". Go code has no .eh_frame and static Go binaries export no symbols, so there is no anchor:
  the gap runs to the END of .text.
  gosmall static: gap 0x495620-0x635ac0 = 1.6 MB of 2.2 MB .text treated as data; every function
  past it (all package init funcs, net/http, ...) has no translation -> first icall into it = violation.
  etcd: gaps 0x52cde0-0x5d62c0 and 0x5d63e0-0xe0d160 (8.3 MB of 10.5 MB) -> only 344k insns decoded.
- Any Go program that links crypto/* (net/http, TLS, every cloud Go binary) has this marker.
- Rewriter cost: containerd (48 MB) >12.7 GB RSS @13 min, killed; ctr (25 MB) 7 GB @4 min, killed
  (machine has 15 GB). etcd 5.75 GB/40 s (but only because 80% of text became gap).
- Verdict: Go INCOMPATIBLE (startup crash on every binary tested), and rewriting large Go binaries is
  beyond a 16 GB host.

## Apache 2.4.58 (event MPM, 22 modules incl. ssl/http2/rewrite/deflate/proxy/proxy_fcgi) + PHP-FPM 8.3 (protected both)
- Functional battery (func.sh: HTTP/HTTPS/h2/h2c, gzip, rewrite, 403/404, range, HEAD, proxy, PHP via fcgi, POST): identical.
- 4x graceful restart under wrk load: OK both. php-fpm USR2 reload (re-exec of itself): OK, still protected (136 store maps).
- PHP-FPM workers log "binCFI: denied: executable memory ..." once per worker (pcre.jit=1 default) -> PCRE falls back to interpreter.
- Indicative (machine loaded by MariaDB mtr): PHP page 8256 -> 2144 req/s (0.26x). Static big file ~same.

## PHP 8.3.6 run-tests (12553 tests; Zend + 22 ext dirs + sapi/cli; opcache loaded, deny)
- orig: 132 fail / 11263 pass.  protected: 883 fail / 10510 pass  (751 extra, 0 fixed).
- 692 extra = JIT/executable memory:
  - 335: pcre.jit=1 default -> binCFI denies exec mmap -> PHP "Warning: preg_match(): Allocation of JIT memory failed, PCRE JIT will be disabled" + binCFI line on stderr. Functionally falls back.
  - 357 (354 opcache/tests/jit): opcache.jit_buffer_size>0 -> "mprotect() failed [13] Permission denied" x5 then
    "binCFI: CFI violation: ijmp at ... to <jit buffer>" -> SIGABRT. Enabling opcache JIT crashes PHP.
- 59 other: 23 iconv (gconv module store miss -> exit 127; fixed by `--manifest gconv`, my omission),
  31 stderr pollution "exec not followed, CFI not enforced: /usr/bin/tee|cat|ls..." in captured output,
  3 proc_open with explicit env (child = rewritten php.cfi without BINCFI_STORE/HOME -> SIGSEGV; also `env -i php.cfi` -> SIGSEGV),
  1 stderr pipe content changed (proc_open_bug64438 reads 146 bytes instead of 4097).

## Varnish 7.1.1
- INCOMPATIBLE: VCL is compiled at runtime to vgc.so and dlopened. deny: "binCFI: denied: not instrumented: vcl_boot.../vgc.so",
  "Running dlopen failed, exited with 127", "VCL compilation failed" -> varnishd refuses to start. warn: dlopen subprocess SIGSEGV.

## MariaDB extended suites (22 suites) — final
- original: 2893 pass / 0 fail.  protected: 2887 pass / 0 fail.
- The 6 not passing self-skipped: encryption.innodb-redo-nokeys x2, innodb.doublewrite x4 -> "[ skipped ] Extra checkpoint 1 after ..."
  (the test skips itself when InnoDB took an unplanned checkpoint: timing under slower execution, not a functional error).

## Python 3.12 + FastAPI/uvicorn(uvloop,httptools)/pydantic-core/orjson/cryptography (Rust & C extensions), protected
- Prewarm python3.12 + python3 manifest + 32 venv extension modules: 173 modules, 127 s, 4.3 GB peak; 1 FAILED: numpy _multiarray_umath
  ("strong anchor 0x7dddd0 does not decode") -> AVX512-FP16 (EVEX map5) instructions, capstone 5.0.7 cannot decode (1418 such insns).
- FastAPI service, 2 uvicorn workers (spawned via multiprocessing -> followed, 193 store maps each): client checks (9 + 320 concurrent
  requests incl. ECDSA/Fernet/zlib/sqlite/pydantic validation errors): identical to original.
- `import numpy` under protection: exit 127 (store miss). => pandas/scipy/sklearn stacks cannot run.

## Experiments toward GENERAL fixes (prototypes in ~/bincfi-eval/experiments, wrapping the tip's bincfi; repo untouched)
- Go binaries have exactly ONE strong anchor (the entry point): no .eh_frame for Go code, no exports.
- symtab_anchors.py (+ .symtab FUNC symbols as anchors; generic ELF): hello-crypto gap 0x474620-0x48652b -> 0x474630-0x47463f
  (only the marker's 15 data bytes); protected program runs. Does not help stripped (-ldflags=-s) builds.
- calltarget_anchors.py (direct-call targets from decoded code): 0 new anchors -> Go code past the marker is reached only
  through pointers in data. Not sufficient.
- dataptr_anchors.py (aligned 8-byte words / relocated pointers in non-exec segments that point into a gap, validated by
  clean decoding to a terminator, dropped on conflict = weak anchors): stripped hello-crypto runs (78 anchors, 1 round).
  srv-pie (net/http): gap reduced to the 15 marker bytes (255 anchors, 1 conflicting candidate 0x609e68 dropped: a data
  word that points into the middle of a jne -> weak anchors MUST lose on conflict). srv-static: cascading "branch into a
  gap" gaps remain (84 KB) -> needs proper in-sweep implementation (re-blame after removing the root gap).
- NEXT corner case exposed (srv-pie): "ret at main.main.gowrap1 to runtime.goexit+1": Go writes a SYNTHETIC return
  address (FuncPCABI0(goexit)+PCQuantum, materialized by a RIP-relative LEA) on every new goroutine stack; it is not
  call-preceded -> BinCFI's RET policy (RA only) rejects it. Same class: glibc makecontext/__start_context (binCFI handles
  it with a glibc pattern P6), coroutine libraries. General option: RET targets = RA ∪ materialized code constants (CK),
  a measurable policy relaxation; pattern-matching goexit would not be acceptable.

## V8 root cause (tip `bincfi analyze` of libnode.so.109: 201 s, 5.3 GB)
- 6.70M instructions, 0 gaps. JSEntry builtin (0xc7e500) IS decoded code, preceded by int3 padding (32-byte aligned),
  but in none of RA/EH/ES/CK/CC: V8 computes builtin entry = embedded_blob_code_start + offset (from a data table).
  No direct call to it. => target-discovery miss for computed code addresses (not a disassembly problem).
- General fix direction: function-entry evidence (instruction start after inter-function padding / FDE / symbol / direct
  call target) as icall targets; V8-specific table parsing would be pattern matching (rejected).

## More corner cases (tested on snap and tip)
- C16 LD_PRELOAD of a non-store library (agents/allocators): deny -> exit 127 at start (both).
- C17 `ulimit -s unlimited` + `ulimit -v 8000000`: protected thread creation -> "binCFI: cannot map a shadow stack for a
  thread"; original fine (both). Per-thread ring sized from RLIMIT_STACK (max 4 GiB reserve).
- C11(c) tip: scrubbed-env child keeps the store (fixed) but falls back from deny to warn -> RWX mmap ALLOWED in it.
- C06 tip: backtrace() fixed (translated FDEs) but gdb still shows ?? : unwind info is in `.bincfi.eh_frame` (gdb reads
  only .eh_frame/.debug_frame by name) and no symbol covers .bincfi.text (profilers/gdb/addr2line cannot name frames).
- JIT in warn mode (HAProxy): SIGSEGV at libpcre2+0x4a4a7 = instruction after `call *%rsi` in the ORIGINAL (non-exec)
  text: binCFI's paired calls push the original return address; the JIT code's native `ret` jumps there.

## CPython 3.12 regression suite (tip 8a9fd75, deny, -j, --timeout 600)
- 474/483 files run. Original: 20 files fail. Protected: 31 files fail. 5 files (threading, interpreters, _xxsubinterpreters,
  exceptions, repl) hang or exit non-zero in the ORIGINAL too and are excluded from both runs.
- binCFI-caused: test_signal (SIGABRT, C18 new), test_ctypes (exit 127: CDLL libGL not in store, C13), test_perf_profiler
  (perf trampoline exec memory, C19 new), test_subprocess 2 + test_asyncio.test_events 3 (stderr warning, C12).
- Load-only (pass in isolation 2-6x): test_generators, test_pdb, multiprocessing fork/forkserver/spawn test_processes,
  test_asyncio.test_runners (timeout).

## C18 (NEW, high): false shadow-stack violation with signal handlers on a sigaltstack (snapshot AND tip)
- test_signal StressTest aborts: "CFI violation: ret (return address changed; shadow stack)"; return addresses are legit.
- gdb at the abort: ring top=0, the entries just above are popped handler frames.
- Mechanism (lookup.s): ring slots are ordered by their low 32 bits with a signed compare (sub; jg). A handler on another
  stack (SA_ONSTACK) ranks arbitrarily. If it ranks ABOVE, its first push drops all of the interrupted code's entries and
  reuses their indices. A signal landing in __bincfi_ret between the `slot` load (lines 220-221) and the R'/R'-R loads
  (223-224) makes the check read the handler's R' -> false violation. Otherwise: silent loss of all live entries
  (downgrade to the table check).
- C program with a forced ranking: above -> abort at once (3/3 + 4/4); below -> 6 s, ~600k signals, OK.
- CPython + faulthandler (gives the main thread an altstack; CPython installs every handler SA_ONSTACK): ABOVE aborts 18/18
  runs, below passes; ASLR decides, about half of launches. A 1 kHz SIGPROF profiler aborts within 0-1 s.
- General fix: the signal trampoline pushes a barrier entry (slot 0), rt_sigreturn pops to it; read entries with one
  16-byte load; order entries by stack (base in the barrier), not by raw address.

## C19 (NEW): CPython 3.12 perf trampolines (-X perf, PYTHONPERFSUPPORT=1)
- deny: "executable memory outside any module" -> "Fatal Python error: init_interp_main: can't initialize the perf
  trampoline" (exit 1). sys.activate_stack_trampoline("perf") -> SystemError (CPython error-path bug exposed by EACCES).

## Performance additions (snapshot)
- MariaDB sysbench 16 thr: point_select 0.71, read_only 0.58, read_write 0.50. memcached memcslap: no slowdown.
- Start-up: python -c pass 16 -> 90 ms (bincfi run) / 28 ms (loader directly); php -r '' 6 -> 13 ms; redis -v 5 -> 10 ms.
- Idle PSS: redis +1.3 MB, postmaster +3 MB, php-fpm worker +0.3 MB. Store: 0.9 GB.

## Rust: ripgrep 14.1 + fd 9.0 (Ubuntu builds), tip, deny
- Rewrite: rg 27 s / 0.97 GB, fd 16 s / 0.62 GB (Rust binaries carry .eh_frame: no anchor starvation, unlike Go).
- 14-check battery (threads, Rust regex/SIMD, Aho-Corasick, PCRE2 -P, gzip -z child, JSON, mmap, multiline, fd -x spawns):
  identical (json differs only in rg's elapsed-time stats). rg -P: JIT denied, PCRE2 interpreter fallback + 1 stderr line.
- Full-tree literal scan: 0.031 s -> 0.039 s (1.27x).

## 2026-12-24: re-run harness (bce) and two new cases
- glibc 2.39-0ubuntu8.13 -> 8.14 (unattended apt, 06:37) made every loader stale; after install-loader, libm.so.6 store miss; fixed by
  `bce refresh` (install-loader + re-prewarm: tip 24 s, snap 80 s). -> C20 (documented limitation; apt hook covers the loader only).
- `bincfi rewrite NAME --prewarm` (bare or ./NAME) prewarms no dependencies beyond the base set; copy exits 127 (libatomic for redis-cli);
  post-rewrite audit silent too (same dependencies() call). -> C21.
- Harness validation: snap quick = 12-23 results (nginx/memcached identical, haproxy 17 known, apache/pyapp/rust identical);
  tip nginx-tests identical to original (first time run on tip); tip haproxy 17 known; tip memcached/apache/pyapp/rust identical.
- Harness pitfalls found and fixed: perl XS auto/nginx/nginx.so must be prewarmed for nginx-tests; haproxy TMPDIR must be <= 17 chars
  (unix socket path limit; ssl_curves.vtc fails for the original too otherwise).

## 2026-12-24 (later): timed `bce full` of m5d = 2fe96d9 (merge of PR#9, M5d strict shadow stack)

- Wall time, fresh variant, 20 cores: build 12m46s (light + heavy), test 31m16s, perf 18m59s, repro 8m02s, total 71m03s.
  With the two suite fixes below, about 80 min. Details: runs/m5d/full-timing.txt, runs/m5d/SUMMARY.md.
- Harness bugs found by this first from-scratch run, fixed: php ran the whole tree (18,693 tests) instead of the baseline's 23 dirs
  (12,553); redis's corrupt-dump-fuzzer hits a redis 7.0.15 test-framework bug (reproduces with the original binary) that aborts the
  whole runtest, now skipped; uvicorn was never stopped (`&` applied to `cd && ... && setsid`); VTest leaves haproxy instances behind
  when a test fails early, now reaped; build prewarmed the copies instead of the originals (found C23); `-q` hid rewrite warnings.
- M5d fixed C18 (sigaltstack race) and C17 (ulimit -v threads). New: C22, PHP fibers and every Go program stop at the first return after a
  stack switch M5d does not follow (documented limitation, usage.md section 9); 89 php tests. C23 (prewarm of a copy) present on snap too.
- Functional suites on m5d: all OK against baselines once C22's 89 php tests are counted as known.

## 2026-12-24: m5d overhead breakdown

See `overhead.md`. Where m5d's extra CPU goes:

| workload | main cost |
|---|---|
| MariaDB, PostgreSQL | shadow-stack call/return pair, 50-60% (calls about twice the returns) |
| CPython | indirect jumps, up to 94%: the computed-goto dispatch hits `ret $128`, which always mispredicts |
| nginx, Redis | jumps and cross-module calls through ld.so's dispatcher, 20-45% each |

Next steps, by what the ablations remove:
- per-site `jmp *` instead of `ret $128`;
- a translated GOT filled at load time;
- a cheaper call/return pair.

Variant `ncr` removed the stub's read of `R'-R` from code. It gained nothing: the stall moved
elsewhere. The pair's cost is the per-call-site stub machinery as a whole.
