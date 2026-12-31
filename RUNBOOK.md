# binCFI evaluation runbook

How to re-run the 2026-12-23 evaluation against any binCFI version with one
command per step. Every step prints a short verdict and keeps the raw logs on disk, so you only open a log when
something is new.

**Rules carried over from the original task**
- Never write to `~/claude-projects/binCFI`. `bce add` only reads it: `git clone --no-hardlinks`, or `rsync` *from* it.
- Everything lives in `~/bincfi-eval` plus the loader symlinks `~/bce-*`. Nothing is installed system-wide.
- Runs use deny mode (`BINCFI_UNINSTRUMENTED=deny`); a cover app with `CV_WAIT` (varnish) is prewarmed and runs in wait mode (section 11).
- `bce` stops only the servers it started (by process group or pid file).

## 1. Evaluating a binCFI version

Nothing here depends on a particular binCFI version. `snap` (4c74ccc, the snapshot used on 2026-12-23) is the
default variant and is fully built; any other commit becomes a variant with `bce add`.

```bash
cd ~/bincfi-eval
./bce add new <git-ref>          # any commit/branch/tag; or: ./bce add new --worktree       seconds
#   if the feature needs a flag or env var: edit variants/new.conf (REWRITE_FLAGS=..., RUN_ENV=...)
./bce build new all              # protected binaries + store (light 8 min, heavy +5)     ~13 min, ~1 GB
./bce test new quick             # nginx memcached haproxy apache pyapp rust               ~3 min
./bce test new all               # + redis pg php cpython mariadb cover                    ~38 min + cover
#   cover = the 257 functionality scenarios of 37 programs (section 11), original vs new: 20 min on the
#   originals; a fresh variant also prewarms every app first (libLLVM 20 alone 15 min, ~18 GB memory+swap)
./bce perf new                   # 6 benchmark groups, original vs new                     ~19 min
./bce repro new                  # 25 catalog repros: which failures still reproduce       ~10 min
./bce report new                 # writes runs/new/SUMMARY.md
# functionality only (all coverage scenarios, triage of failures, catalog repros, a report): section 12
./bce func --ref <git-ref>       # writes runs/<v>/FUNCTIONALITY.md; exit 1 if there are new failures
./bce func --worktree            # the same for uncommitted work (section 12, "Evaluating the latest binCFI")
# or all of it, unattended:  mkdir -p runs/new; nohup ./bce full new > runs/new/full.log 2>&1 &
#   full = refresh if needed, build all (light + heavy: node and java, for repros C07/C08), test all,
#   perf all, repro all, report. It writes the wall time of each phase to runs/new/full-timing.txt
#   (also in SUMMARY.md); a failed build step does not stop the tests (they SKIP what is missing).
#   Measured on a fresh variant (m5d, 2026-12-24, 20 cores): build 12m46s, test 31m16s, perf 18m59s,
#   repro 8m02s, total 71m03s. That run predates two suite fixes (redis now runs in full: +7 min;
#   php runs the baseline's directories: same time), so expect about 80 min end to end.
```

**Before any run:** every command checks first that protected binaries can start. If the system glibc changed
since the build (apt updates it every few weeks), it stops with "run: ./bce refresh <v>". Refreshing (new loader
plus re-prewarm) takes 1–2 minutes per variant (catalog C20).

**Reading results (keeps token use low)**
1. Read `runs/<v>/SUMMARY.md` first. It is about 60 lines.
2. For a suite marked `NEW`, read only the `## NEW` section of `runs/<v>/<suite>.diff`.
3. Open the raw log `runs/<v>/<suite>.log` only for one of those items, and grep it rather than reading it whole.
4. For a repro marked `NOT-SEEN`, read `runs/<v>/repro/Cxx.txt` to confirm the fix, then compare with
   `repros/Cxx-*/output-tip.txt`.

Do not re-run the original binaries. Their results are stored in `baseline/`, and the protected-only failures that
were already explained are in `expected/`.

## 2. Variants

`variants/<name>.conf` defines each variant. `lib/variant.sh` reads it, given `BCV=<name>`, and sets the following
for every script, suite and repro:
- `$B` (bincfi CLI), `$LDR` (loader), `$BINCFI_STORE`;
- the protected binary paths `$NGINX_CFI`, `$PHP_CFI`, `$FPM_CFI`, `$APACHE_CFI`, `$PG_CFI_BIN`, `$MDB_CFI`,
  `$MDB_TEST`, `$MEMCACHED_CFI`, `$REDIS_CFI`, `$REDIS_CLI_CFI`, `$REDIS_BENCH_CFI`, `$HAPROXY_CFI`,
  `$VARNISH_CFI`, `$NODE_CFI`, `$RG_CFI`, `$FD_CFI`, `$REDIS_TREE`, `$MEMC_TREE`;
- `bcwrap` (runs a program that is not rewritten on disk under binCFI, e.g. python or java).

| variant | what | notes |
|---|---|---|
| `orig` | the unprotected binaries | only used to rebuild baselines (`bce test orig X`, then `bce baseline X`) |
| `snap` | snapshot 4c74ccc | legacy paths in `work/`; rg/fd missing (`bce build snap rust`) |
| `tip` | 8a9fd75 "Release 0.2.0" (`decf00d` has the same tree) | `cfi-tip/`; memcached, mariadb, apache, php-fpm, redis-cli/bench missing (`bce build tip`) |
| `<new>` | `bce add <new> <ref>` | `v/<new>/{src,loader,store,cfi}`, loader symlink `~/bce-<new>` |

- **Names:** at most 7 characters, because the loader path becomes the binaries' PT_INTERP and must be at most 27
  bytes.
- **`REWRITE_FLAGS`:** added to every rewrite and prewarm. After changing it, use a fresh store and
  `FORCE=1 bce build <v>`.
- **`RUN_ENV`:** exported for every run.
- **Hardware CET:** this WSL kernel has no `CONFIG_X86_USER_SHADOW_STACK`. A mode that uses the hardware CET shadow
  stack cannot run here. A software version of the same rules can.

## 3. Build (`bce build <v> [light|heavy|all|component...]`) and refresh (`bce refresh <v>`)

- **Refresh:** `bce refresh <v>` reinstalls the variant's loader from the current system `ld.so`, re-prewarms
  every protected binary of the variant, then re-runs the build (plugin prewarms, plus anything missing).
- **When to refresh:** after any glibc or library update (C20). A stale loader, or a store miss for an upgraded
  library, makes every protected program exit 127.
- **Absolute paths:** always pass absolute paths to `bincfi rewrite`/`prewarm`. A bare name (`server` or
  `./server`) silently skips its dependencies (C21). `lib/build.sh` uses absolute paths throughout.


- **light** (default): `nginx php apache pg mariadb memcached redis haproxy varnish python rust`.
- **heavy**: `node java`. Only repros C07/C08 need these, and they expect a failure.
- Outputs that already exist are kept; `FORCE=1` rebuilds them.
- Each step prints one line with time and peak memory. The full output goes to `$C/build.log`.
- Each component rewrites its executables and prewarms the plugins they `dlopen`: nginx modules plus perl, PHP
  extensions plus gconv, Apache modules, PostgreSQL lib/*.so except llvmjit (C02) plus pg_regress's .so plus
  sh/bash, MariaDB plugins, varnish vmods, and python3 with the FastAPI venv's 32 extension modules (numpy fails:
  C15).
- It also creates the per-variant test trees (redis and memcached trees with the binaries symlinked in, and a
  mysql-test copy).
- The rewriter peaks at about 3 GB on mariadbd. containerd exceeds 11 GB (C10) and is not built.

## 4. Functional suites (`bce test <v> [quick|all|suite...]`)

Each suite prints one line:
`suite STATUS new=N flaky=F known=K known-passing=G baseline=B | totals | time`.
- **NEW:** fails under `<v>`, did not fail with the original binaries, and is not in `expected/<suite>.known`.
  These are the only items to investigate.
- **FLAKY:** a new CPython failure that passed when re-run alone. The re-run happens automatically when there are
  at most 25 such failures.
- **KNOWN:** a protected-only failure that was already explained; the explanation is next to it in the `.diff`.
- **KNOWN-BUT-PASSING:** an explained failure that no longer fails. Either it is fixed, or the run did not reach it.
  This is where a fix shows up.
- **BASELINE-ONLY:** fails with the original binaries but passes here. Usually environment noise.

| suite | what is run | original (baseline) | known protected-only failures (2026-12-23) | time |
|---|---|---|---|---|
| nginx | official nginx-tests (rev a551a29), 453 files / 5115 subtests, 10 dynamic modules | 3 files fail | none | 1 m |
| memcached | official `t/`, 95 files | 2 | none | 1 m |
| haproxy | official reg-tests via VTest, 203 | 7 | 17: C03 (PCRE2 JIT) | 2 m |
| apache | 26 content/protocol checks: Apache event + PHP-FPM, TLS, h2, h2c, proxy, cache | exact output match | none | <1 m |
| pyapp | FastAPI/pydantic-core/orjson/cryptography/uvloop/httptools service + httpx client | exact output match | none | <1 m |
| rust | ripgrep 14.1 and fd 9.0, 14 checks against the originals | built in | none (`-P` falls back from JIT) | 1 m |
| redis | official runtest, 2852 tests | 0 | 1: C06 (crash report symbolization) | 7 m |
| pg | regression + isolation + 31 contrib modules on a fresh cluster (jit=off) | dblink and postgres_fdw | none | 3 m |
| php | php-src 8.3.6 run-tests over the whole tree, 16 extensions + opcache | 132 | 751: 692 C04/C05 JIT, 35 C12/C11, 23 C13 (gconv; now prewarmed), 1 other | 8 m |
| cpython | 3.12 regrtest (Ubuntu testsuite), minus 5 tests that hang unprotected too | 20 | 8: C18, C13, C19, C12 x2; load flakes x5 (3 listed in known) | 15 m |
| mariadb | mariadb-test-run: main + 22 extended suites, about 4000 tests | 0 fail, 751 skipped names | 2 timing self-skips, 6 setup artifacts from that day | 35 m |
| cover | the coverage scenarios of section 11, every app (`bce cover <v> all`: light, heavy, paper, cloud); also `cover-light`, `cover-heavy`, `cover-paper`, `cover-cloud` for one group | scenarios not PASS on the original (NONDET, BROKEN) | `expected/cover.known` (the `cover-*.known` are links to it) | see below |

**The `cover` suites** run `bce cover` from `bce test`, so `bce test <v> all` and `bce full` include the functionality
scenarios. A failure item is a scenario (`app/scenario`) whose verdict in that run is not PASS or SKIP (WARN, DIFF,
JIT, MISS, CRASH, TIMEOUT, VIOLATION...); the same NEW/KNOWN/BASELINE-ONLY logic applies, with `expected/cover.known`
as the explanations. A new item is re-run alone once (FLAKY if it then passes: GUI timing). The log
(`runs/<v>/cover.log` and so on) ends with that run's verdict lines; every scenario's own results stay where
`bce cover` puts them (`runs/<v>/cover/`, section 11). Baseline: `bce test orig cover; bce baseline cover` (and the
same per group). Measured 2026-12-25: originals 20 min (257 scenarios); m14 46 min, with the first prewarm of the light and heavy
apps (the paper group's was done already: about 25 min more on a fresh variant, libLLVM 20 alone 15 min, about 18 GB
of memory and swap). `cover` is in `all`, not in `quick`.

**Constraints on running suites**
- **Concurrency:** don't run the same suite for two variants at once. The PHP suite writes into its test tree,
  and the servers use fixed ports. Different suites can run at the same time.
- **Ports:** Apache test 28091/28454; uvicorn test 27091; pg test 55460.
- **HAProxy TMPDIR:** HAProxy's TMPDIR is `/tmp/bh-<v>` on purpose. The deepest Unix socket path in reg-tests
  is TMPDIR plus about 90 bytes, and the limit is 107. A longer TMPDIR makes `ssl_curves.vtc` fail for the
  original binary too.
- **Rebuilding a baseline:** `bce test orig <suite>`, then `bce baseline <suite>`. Do this only if a test tree or
  package changes.

## 5. Benchmarks (`bce perf <v> [redis nginx mdbmc pg phppy startup]`)

- Each benchmark runs the original and the protected binary alternately, 3 rounds, and reports medians and the
  ratio `<v>/original`.
- **Ratio direction:** for rps/tps, below 1 means slower. For seconds/ms, above 1 means slower.
- **CPU pinning:** servers on CPUs 0-5, load generators on 8-15. The machine needs at least 16 CPUs.
- **Ports:** Apache 28080/28443 (original) and 28081/28444 (protected); uvicorn 27080/27081; pg 55470/55471;
  redis 29400-29402; memcached 29211; MariaDB 29306; nginx 18080/18443/18081.

Output files:
- `runs/<v>/perf-<b>.txt`: raw numbers;
- `runs/<v>/perf-<b>.summary`: medians and ratios;
- `runs/<v>/perf-summary.txt`: all benchmarks.

Reference ratios for snapshot 4c74ccc, from `perf/*.txt` (produced by the older `perf/*.sh`, same settings):

| benchmark | ratio (protected / original) |
|---|---|
| nginx static small / regex / TLS / gzip / proxy / index | 0.46 / 0.63 / 0.35 / 0.88 / 0.92 / 1.04 |
| redis LRANGE_100 / MSET / GET pipelined x16 (SET, GET, INCR, LPUSH ≈ 1, noisy) | 0.42 / 0.46 / 0.40 |
| MariaDB sysbench point_select / read_only / read_write | 0.71 / 0.58 / 0.50 |
| memcached memcslap (seconds; < 1 = faster, within noise) | 0.82 |
| pgbench select-only / tpcb-like / connect-per-txn | 0.69 / 0.58 / 0.74 |
| PHP Zend/bench.php (seconds) | 11.0 |
| Apache + PHP-FPM rps | 0.30 |
| FastAPI /ping, /work rps | 0.47 / 0.47 |
| Python CPU mix (seconds) | 4.56 |
| start-up: python, php, redis, nginx (ms) | 16→90 (28 with the loader called directly), 6→13, 5→10, 1.7→2.1 |
| idle memory: redis RSS, postmaster RSS (kB) | 7244→9000, 3148→7452 |

A shadow-stack change shows up most in call- and return-heavy work: the PHP and Python CPU numbers, MariaDB
read_write, and redis MSET/LRANGE.

## 6. Failure catalog repros (`bce repro <v> [all|fast|Cxx...]`)

- These are the 25 cases in `repros/CATALOG.md` (C24, C25 from the paper programs, 2026-12-25); each one is `repros/Cxx-*/repro.sh`, run with `BCV=<v>`.
- `repros/checks.tsv` holds one regex per case that matches the output while the failure is still present.
  - **PRESENT:** still reproduces.
  - **NOT-SEEN:** the regex did not match. Either it is fixed or the repro broke, so read the output.
- `fast` skips C10, which rewrites containerd to exhaust memory (~10 min, 11 GB).
- C18 (sigaltstack versus the software shadow-stack ring) and C17 (shadow-stack mapping under rlimits) are the
  checks most relevant to a shadow-stack redesign. A design with CET-like rules must also handle `longjmp`,
  C++ exceptions, `setcontext`, signals and threads; repros C06, C11 and C18 and the CPython/PHP/MariaDB suites
  exercise those paths.

## 7. Where things are

| path | content |
|---|---|
| `bce` | the driver (help: `./bce help`) |
| `lib/variant.sh` | variant resolver (`BCV` → paths); sourced by everything |
| `lib/build.sh`, `lib/suites.sh`, `lib/perf.sh` | build steps; suites (`run_`/`parse_`/`totals_`/`bins_`); benchmarks (`perf_`) |
| `lib/legacy-import.sh` | how `baseline/` and `expected/` were produced from the 2026-12-23 logs |
| `lib/triage.py`, `lib/funcreport.py` | violation/crash triage; the `bce func` report (section 12) |
| `expected/signatures.tsv` | violation sites already in the catalog, attributed by the triage |
| `variants/*.conf` | one per variant |
| `baseline/<suite>.fails` | failure set of the original binaries |
| `expected/<suite>.known` | protected-only failures already explained: `item<TAB>reason (case id)` |
| `runs/<v>/` | `summary.tsv` (one line per suite run), `<suite>.{log,fails,diff}`, `perf-*`, `repro/`, `SUMMARY.md` |
| `repros/` | `CATALOG.md` (19 cases, analysis, general fixes), `Cxx-*/repro.sh`, `checks.tsv`, `common.sh` |
| `results/report.md`, `results/findings.md` | the 2026-12-23 report and running log |
| `root/` | Ubuntu 24.04 packages extracted with `dpkg -x` (`debs*/`: the .deb files) |
| `work/<app>/` | test trees and sources, the snapshot's protected binaries, the 2026-12-23 logs |

**Test sources** (already in place; listed so they can be recreated):
- nginx-tests: git checkout of the last commit before 2023-04-20 (a551a29).
- haproxy-2.8.30: tarball from haproxy.org, with VTest built against the `devroot/` headers.
- redis-7.0.15 and memcached-1.6.24: source trees. memcached's `t/lib/MemcachedTest.pm` has `relaxed_privileges`
  removed.
- php-8.3.6: source tree.
- postgresql-16.16: `./configure --without-readline --without-icu --without-zlib`; only `src/test/{regress,isolation}`
  is built.
- CPython tests: the `libpython3.12-testsuite` deb, in `pyt/`.
- FastAPI venv: `work/py/venv` (uv, python3.12).

**Older scripts kept as records:** `env.sh`, `perf/*.sh`, `work/*/run*.sh`, `repros/setup-tip.sh`,
`repros/common.sh.2026-12-23`, `work/rust/test.sh.2026-12-23`. They produced the 2026-12-23 numbers; `bce`
supersedes them.

## 8. Extending

- **New suite:** add `bins_X`, `run_X` (writes `$L`), `parse_X <log>` (sorted failure items) and `totals_X <log>`
  to `lib/suites.sh`, and add the name to `SUITES_ALL`. Then run `bce test orig X; bce baseline X`.
- **New known failure:** append `item<TAB>reason` to `expected/X.known`. The item must match the `.fails` line
  exactly.
- **New repro:** create `repros/Cxx-name/repro.sh` (source `../common.sh`; use the `$*_CFI` variables and
  `bc_rewrite`/`bc_run`), add a `checks.tsv` line, and add a `CATALOG.md` section.
- **New benchmark:** add `perf_X` to `lib/perf.sh`, printing `<round> <orig|cfi> <metric> <value>`, and add it to
  `PERF_ALL`.

## 9. Troubleshooting

- **SKIP, "not built":** run `bce build <v> <component>`.
- **A server "did not come up":** check `runs/<v>/apache/logs/` or `runs/<v>/uvicorn.log`. A port may be held by
  a leftover from an interrupted run. Find it with `ss -ltnp | grep <port>` and stop it only if `ps` shows it is
  one of ours (paths under `~/bincfi-eval`). The suites stop their own servers (uvicorn, Apache, PHP-FPM, pg)
  and the haproxy instances VTest leaves behind when a test fails early.
- **Leftover temporary data:** `/tmp/bce-*` (pg clusters, MTR vardir, CPython cwd) and `/tmp/bh-*` (HAProxy
  logs). Also `/tmp/nginx-test-*`: nginx-tests leaves one per test whose nginx failed to start, so a broken
  variant leaves hundreds. All can be deleted when no `bce` command is running.
- **"loader is stale", or exit 127 everywhere:** glibc changed. Run `bce refresh <v>`.
- **Don't edit a script while it runs:** do not edit `bce` or `lib/*.sh` while a `bce` command is running. bash
  reads a script as it executes, so a concurrent edit produces errors like `unexpected EOF` in the running job.
- **Benchmarks need a quiet machine:** never run `bce perf` alongside `bce test` or a build. `ROUNDS=1 bce perf ...`
  is only a plumbing check.
- **"exit 127" or `denied: not instrumented: X`:** X is missing from the store. Prewarm it in the matching
  `b_<component>` (C13 explains why a miss kills the process).

## 10. Overhead analysis (`ov/`): where a variant's CPU goes

Result: `results/overhead.md` (m5d, 2026-12-24). The scripts only read the binCFI source. Ablation variants are
clones of the local clone `v/m5d/src`, patched with `ov/patches/<name>.py`.

| step | command |
|---|---|
| make + build ablation variants (cores 16-19) | `ov/buildvars.sh "jfix:jfix noss:noss xfast:xfast best:jfix+inl+xfast fwdopt:noss+jfix+xfast"` (about 9 min each) |
| check a variant still works | `ov/validate.sh <v> [nginx redis mdb pg py]` (18 checks: bodies, values, sysbench/pgbench errors, py output) |
| timed campaign, interleaved paired rounds | `KSTAT=1 ov/campaign.sh <tag> "orig m5d jfix noss xfast best fwdopt" 3 ["nginx redis mdb pg py"]` → `ov/runs/campaign-<tag>.txt` |
| profiles (cpu-clock, user) | `PERF=1 ov/campaign.sh <tag> "<variants>" 0`; label with `ov/listing.py make` (cache in `ov/cache/`), bucket with `ov/classify.py --json ov/runs/prof-<v>.json ov/runs/<v>/*.data` |
| event counts | variant `cnt` (`ov/patches/cnt.py`); `python3 -I ov/cntd.py ov/bench.sh cnt <bench> cnt` (cntd: a subreaper that reads `/proc/PID/mem` despite ptrace_scope=1) |
| per-event costs | `ov/micro/run.sh <v> 30000000 \| grep " ns" > ov/micro/r3-<v>.txt` (idle machine) |
| the split | `ov/split.py ov/runs/campaign-<tag>.txt [later re-runs...] --prof ov/runs` (paired by round), `ov/model.py` (count model), `ov/summ.py --kstat ov/runs` (throughput, kernel events) |
| where a routine stalls | `ov/ssins.py ov/runs/<v>/<bench>.data <module substring> call.sspush ret.check jmp.lookup` |

Metric: user+sys CPU per request of every server process and its descendants (`ov/sessprocs.py`; PostgreSQL's
children call `setsid()`). Compare user time, paired within a round. The non-pipelined Redis tests are bound by the
client; their CPU differences are below 1 µs and noisy.

## 11. Coverage scenarios (`bce cover <v> [light|heavy|paper|cloud|all|<app>[/<glob>]...]`)

Functionality tests that aim at coverage of real-world programs, kept apart from the functional suites: `bce test`
runs each server's own upstream suite, `bce cover` runs scenarios written here, one file per program in `cover/`.

| | |
|---|---|
| Oracle | differential: each scenario runs as the original, then protected by `<v>` as a whole process (the program, its libraries, its dlopen modules, the programs it executes: all from the variant's store, deny mode), in identical scratch directories (same paths). Exit codes of every protected step, stdout, stderr (minus `binCFI:` lines) and the files left behind must match |
| Verdicts | VIOLATION, JIT (deny mode refused executable memory; the note says whether the program fell back with the same behaviour), MISS, TIMEOUT, CRASH, DIFF (NONDET if the original differs from itself: the scenario needs a filter), WARN (same behaviour, but binCFI said something ran without CFI), PASS, BROKEN (the scenario failed in bash on the original run: `cover/<app>.sh: line N: ...`, a server that never listened, a step reported with `cv_broken`; it tests nothing, the protected run is not made), SKIP |
| Exit codes | per step, as multisets per (step, program) (`lib/rclog-same.awk`); a step killed by SIGPIPE (141: it lost the race with `\| head`, which the slower protected run changes) matches any ordinary exit of that step in the other run; a death by any other signal never does |
| LD_DEBUG census | the original run records the objects it loads (`modules/<app>.txt`). If a child printed the census on its stdout or stderr instead (a seccomp sandbox cannot open `LD_DEBUG_OUTPUT`: man-db, sshd's preauth child), the original is run again without it (note "census off") |
| Store misses | `denied: not instrumented: P` or `exec not followed ... (not in the store)`: P is prewarmed and the scenario re-run, as long as each run reveals modules not prewarmed yet (up to 12: libsasl2 loads its plugins one by one and stops at the first refusal); listed in `runs/<v>/cover/auto-prewarm.tsv` (a dlopen or exec the app's prewarm did not predict). `CV_NOPREWARM` patterns are left unprotected on purpose (gdb's inferior). A scenario filter can swallow the miss line: a protected run that misbehaves with no miss visible is run once more with `BINCFI_LOG=<file>` and the misses found there are prewarmed too (the normal runs never set it: binCFI writing to the program's fd 2 is part of the behaviour compared).
Loaders since binCFI's LDR-29 (PR #14) send their notes to syslog unless fd 2 is a terminal: every protected run
gets `BINCFI_SYSLOG` naming a socket of the harness's (`lib/syslogd.py`), and what arrives there (`prot/syslog`)
counts like stderr (`binCFI-lines`, misses, WARN). Older loaders ignore it and write to fd 2 as before. `bce report` lists every auto-prewarmed module: each is one a user would have to prewarm by hand, and a library missing from the store stops its program (deny: exit 127; binCFI's default warn: a fault at its first call) |
| Apps | light: lynx curl wget git openssl ssh sqlite3 perl python3 bash vim gawk sed grep diffutils archive file iconv binutils gdb poppler groff icu apt sgdisk make rsync; heavy (big rewrites): tshark gcc; paper (Bin-CFI paper's programs not in light: GUIs on a private X display, mplayer, clang-built ssh/scp from `lib/build-openssh-clang.sh`): gedit evince okular gimp lyx mplayer wireshark sshclang; cloud (tier 1 and 2 cloud software as deployed, added 2026-12-28; only software every scenario of which PASSes protected on the latest main: valkey redis memcached nginx haproxy apache postgresql mysql mariadb wordpress node bind9 unbound squid varnish imagemagick pyapp ssh; servers run protected, mostly with original clients; ssh is in light too, an app in two groups runs once). In no group, by name only (it does not run under binCFI): ffmpeg (#35). Not in cloud: python3 (`perf_trampoline` needs `bincfi jit enable`; Python as a service is pyapp). Prerequisites: Ubuntu's nginx, redis-server, postgresql-16, memcached, haproxy, php8.3-fpm (their services disabled); mariadb runs from the extracted `root/` (its package conflicts with MySQL's), with liburing2 installed; pyapp needs `cover/srv/mkpyvenv.sh` (uv, network) once, else SKIP. `bce cover list` shows scenario counts and what is installed. The paper's programs and where each is covered: `results/paper-apps.md` |
| Desktop programs | `cv_gui` in a scenario starts Xvfb on a free display from :140 (abstract socket only: WSL mounts `/tmp/.X11-unix` read-only for WSLg; never WSLg's `:0`) and a D-Bus session bus, both original, in the scenario's process group. No window manager: `cv_win REGEX`/`cv_winc CLASS` wait for a window and give it the keyboard; `cv_key`, `cv_type` (xdotool), `cv_shot NAME [WIN]` (a screenshot once two captures in a row are equal, kept as `NAME.png`, compared), `cv_exit PID` (wait for a GUI program started with `x PROG ... &`), `cv_pdf` (a printed PDF as text and page images: cairo and Ghostscript stamp the print time), `cv_pix` (images by pixels). OpenGL is on, as deployed: GTK 3 and Qt 5 load Mesa's GLX driver (libgallium, which links libLLVM 20) at start-up. libLLVM 20's rewrite takes 15 min and about 18 GB of memory and swap (killed by the OOM killer without swap on this 15.8 GB machine; results/paper-apps.md §4); `CV_GL=off` keeps Mesa out (`GDK_GL=disable`, `QT_XCB_GL_INTEGRATION=none`) on a machine that cannot rewrite it. Qt programs get Qt's own KDE theme (`QT_QPA_PLATFORMTHEME=kde`, `KDE_SESSION_VERSION=5`, kdeglobals `CursorBlinkRate=0`), so no text cursor blinks into a screenshot |
| Wireshark live capture | `wireshark/live_capture` is the paper's experiment: capture on `any` for `CV_WS_SECONDS` (default 60 s, enough per the user; longer: `CV_WS_SECONDS=N`; each run is made twice, original and protected). Wireshark runs with group wireshark for that process only (`sudo -n setpriv --regid`: capturing needs dumpcap, mode 0754 root:wireshark with capabilities); it skips if sudo asks for a password. dumpcap is never protected (binCFI cannot run a program with file capabilities through its loader): the verdict is WARN. The capture is deleted after the checks (it holds real traffic) |
| Shared fixtures | `cover/srv/httpd.py` (deterministic HTTP and HTTPS server, a private CA), `cover/srv/mkpdf.py` (feature-rich PDF), `cover/srv/mkpcap.py` (captures), `cover/srv/mkreport.py` (a large LaTeX report), `cover/srv/sfclient.py` (a client of GIMP's Script-Fu server) |
| Results | `runs/<v>/cover/latest.tsv` (last verdict per scenario: time, app/scenario, verdict, ms orig, ms protected, known, note), `summary.tsv` (one line per app run; a run of some scenarios only is marked `partial`, and the report counts verdicts from `latest.tsv` and takes census and time from the app's last full run), `<app>/<scenario>/{diff,binCFI-lines,orig/,prot/}`, `modules/<app>.txt` (objects the original loaded, from LD_DEBUG: the breadth each app covers), `cover.log` (prewarm output); work trees of non-PASS scenarios stay in `/tmp/bce-cover-<v>/res/` |
| Known gaps | `expected/cover.known`: `<app>/<scenario><TAB>explanation`; the verdict is still computed, shown as [known] |
| Validate a scenario | `bce cover orig <app>` runs the original twice, the second run 1.1 s later (anything stamped with the time of day to the second then differs): everything must PASS; NONDET means the scenario prints or keeps something that varies. A PASS can still hide a scenario that tests less than meant (both runs fail the same way): read `runs/orig/cover/<app>/*/orig/{out,err}` for errors the scenario did not intend |
| Prewarm only | `CV_PREWARM_ONLY=1 bce cover <v> all` fills the store for every app (tshark and gcc take minutes) |

Writing a scenario (`cover/<app>.sh`): set `CV_PROGS` (protected; the first is the app), `CV_PREWARM` (programs it
executes, followed), `CV_MANIFESTS` (dlopen modules: a built-in manifest name or a glob), `CV_NEEDS=(http)` for the
shared server, optional `CV_IGNORE` (find -path patterns of volatile files), `CV_FILTER` (sed -E applied to stdout
and stderr of both runs), `CV_NOCENSUS=1`, `CV_TIMEOUT`, `CV_PREWARM_EXCLUDE` (globs the app's prewarm leaves out), `CV_NOPREWARM` (patterns of misses never chased: varnish's run-time `vgc.so`, C14), `CV_WAIT` (below), `CV_JIT=("PROG:[ENGINE...]")` (`bincfi jit enable` after the prewarm, as a deployment would opt in: node's V8, apache2's PCRE2 and opcache for wordpress, haproxy's and php-fpm8.3's PCRE2; a variant without `bincfi jit` gets a note in `cover.log`). A manifest glob that matches nothing on this machine is left out with a note in `cover.log` (`bincfi prewarm` would stop on it). `cv_setup` makes inputs once with the original tools; each
`sc_<name>` function is a scenario. Inside: `x PROG ...` runs PROG protected (exit code recorded), `xb` in the
background (servers), `xpty` on a pseudo-terminal (`CV_PTY_IN` = keystrokes), `xq PROG` gives the protected command
line for `sh -c`/`script -c`; anything else runs original (clients of a protected server, checks). `$CV_PORT` and
`$CV_PORT2` are free ports, the same in both runs; `$CV_HTTP`/`$CV_HTTPS` the shared server; `$CV_FX/ca.crt` its CA.
`o PROG` runs the original explicitly (for helpers taking x or o). `cv_wait_port` asks the kernel (`ss`) and never
connects (a probe would use up `openssl s_server -naccept 1`). Keep output deterministic: fixed dates
(`SOURCE_DATE_EPOCH`, `TZ=UTC` are set; tools that stamp the time regardless — tar volume labels, sgdisk GUIDs,
`openssl ca -revoke`, text2pcap without a date, poppler's PDF writers, GIMP's Exif/XMP, cairo's and Ghostscript's
printed PDFs — need pinning, `CV_IGNORE` or comparing what the file shows: `cv_pix`, `cv_pdf`), no PIDs (GNU tar's
POSIX sparse headers), no addresses, no timings, no random data in compared files (write it under `$TMPDIR`, which
is not compared). Wrappers that echo `[rc=N]` must not sit inside a pipe whose output is compared. Servers (the cloud group): `xb` then `cv_wait_port`; their logs go to `$TMPDIR`; ports beyond `$CV_PORT`/`$CV_PORT2` come from a helper in the scenario that asks `ss` (`cv_free_port` exists only in the engine), and nothing compared may name them (a config file naming one is removed before the run ends); a bare `wait` would wait for the scenario's servers too: wait for the PIDs you started; data directories made once (MySQL's `--initialize-insecure`) live under the setup's `$CV_W`, outside the copied inputs, and each scenario copies them into `$TMPDIR`. Filters must let `^binCFI: ` lines through (gdb's wrapper once dropped every line naming libthread_db, the refusal included).

**Wait mode (`CV_WAIT`).** An app that compiles and loads native code at run time cannot run in deny mode, however
complete its prewarm (varnish: every VCL becomes a new `vgc.so`, C14). Its file sets `CV_WAIT` to the name patterns of
those modules. The app is prewarmed like any other; then the engine starts `bincfid` on the variant's store (socket
`/tmp/bce-cover-<v>/svc/bincfid.sock`), runs the protected side with `BINCFI_UNINSTRUMENTED=wait`, and stops the
service after the app. The service's log is the evidence, per protected run in `prot/service`:
- each `CV_WAIT` pattern must have been rewritten in that run, or the verdict is BROKEN ("wait mode not exercised");
- any other module it rewrote is a gap of the prewarm: named in the note and in `auto-prewarm.tsv`.

A variant without `bincfi daemon` (before 0.4.0) skips the app. The runs have one user; Varnish as Ubuntu's service
starts it (root, `-j unix,user=vcache`) is not covered: `bincfid` serves only its own user (binCFI #34).

## 12. Functionality test and report in one command (`bce func`)

For a new binCFI version, one command runs the functionality test, analyses what failed and writes a report.
Nobody needs to read logs unless the report lists a new failure, and even then the report already holds the
analysis.

```bash
cd ~/bincfi-eval
./bce func --ref origin/main          # a commit of ~/claude-projects/binCFI (read only): makes variant f<6 hex> if needed
./bce func --worktree                 # the uncommitted tree of ~/claude-projects/binCFI (copied; variant w<mmddhh>)
./bce func m14                        # or an existing variant
#   --groups light|heavy|paper        a part only (default all: 37 programs, 257 scenarios; about 45 min on a
#                                     prewarmed variant; a fresh one adds the first prewarm, libLLVM 20 alone
#                                     15 min and about 18 GB of memory plus swap: don't run it next to other heavy jobs)
#   --vs <v2>                         compare verdicts with v2 (default: the other variant with the most results)
#   --repro none|all|fast|"C24 C25"   catalog repros run too (default: the 10 that need no `bce build`)
#   --report-only                     run nothing; triage and report from the last results
# unattended: nohup ./bce func --ref origin/main > /tmp/func.log 2>&1 &
```

Exit status 0 means no new failure, 1 means new failures, 2 or 3 means it could not run. The command prints the
verdict and writes `runs/<v>/FUNCTIONALITY.md`:

| Section | Content |
|---|---|
| header | binCFI commit and subject, scenario count, machine, what it was compared with, wall time per phase |
| Verdict | new failures (or none), verdict counts, known failures by case |
| New failures | per scenario: harness note; for VIOLATION and CRASH, the triage (below); for others, the first 40 lines of the original-vs-protected diff and binCFI's messages; file paths and the re-run command |
| Flaky | new failures that passed when re-run alone |
| Changes since `<v2>` | scenarios whose verdict changed (now pass, stopped passing, changed kind) |
| Per program | group, scenarios, verdicts, modules loaded (dlopen), time |
| Known failures | grouped by explanation; **check:** when the triage points at a different case than the explanation (a known failure hiding a new one) |
| Known failures that now pass | candidates for removal from `expected/cover.known` |
| Modules prewarming missed | modules auto-prewarmed during the run: each one a user would have to prewarm by hand |
| Failure catalog repros | PRESENT / NOT-SEEN |

**Evaluating the latest binCFI.** Each variant has its own loader (`v/<v>/loader`, linked as `~/bce-<v>`) and
its own store (`v/<v>/store`), both made from that variant's own tree. The eval never uses the system loader
`/lib64/ld-bincfi64.so.2`, nor `~/.cache/bincfi/store`.

- **Pick the source:**

  | to evaluate | command |
  |---|---|
  | a pushed branch or PR, the usual case | `./bce func --ref origin/<branch>`. `origin/<branch>` is the main checkout's remote-tracking ref, which the other session updates when it pushes. To check what it points at: `git -C ~/claude-projects/binCFI log -1 origin/<branch>` |
  | work not committed yet, in the main checkout | `./bce func --worktree` (or `./bce add <name> --worktree; ./bce func <name>`). The tree is copied when the command starts, so wait until the session working there has finished editing |
  | a commit already evaluated | `./bce func <v>` reruns it; `./bce func --ref <ref>` reuses the variant that has that commit |

- **Always use a new variant for a new tree.** Never point an existing variant at different code.
  - Store formats change. Format 12 copies (PR #21) are refused by an older loader, and a format 12 loader
    refuses format 11 copies.
  - A new variant starts with an empty store, so everything in it is rewritten by its own tree. This happens on
    the first `bce func`, `bce cover` or `bce build`.
  - Old variants keep working with their own loader and store.
- **Expect a long first run.** A fresh variant pays for prewarming every program once: about 25 extra minutes,
  libLLVM 20 alone 15 minutes and about 18 GB of memory plus swap. Don't start it next to another memory-heavy job,
  such as a binCFI test suite, `compare_analysis.py`, or the distribution roots.
- **The loader stamp.** `bincfi install-loader` prints it ("made by binCFI <hash>"), and it identifies the tree.
  A `--worktree` variant records `COMMIT=<head>+worktree-<date>` in `variants/<v>.conf`. Once that work is committed
  and pushed, evaluate `--ref origin/<branch>` as a new variant if exact provenance matters. The stamp changes, but
  the runtime may be identical.
- **When the system glibc changes.** `bce func` refreshes on its own: a new loader, then a re-prewarm (catalog C20).
- **Feature flags.** A feature that needs flags or environment variables gets them through
  `REWRITE_FLAGS`/`RUN_ENV` in `variants/<v>.conf`. Use `bce add` first, edit the file, then `bce func <v>`.

**Triage** (`lib/triage.py`, also `./bce triage <v> [--rerun] [app/scenario...]`):
- **The triage run.** A scenario whose verdict is VIOLATION or CRASH is run once more, protected, with
  `LD_DEBUG=files`, which the binCFI loader honours. `lib/cover.sh` `cv_triage_run` makes it and saves it in
  `runs/<v>/cover/<app>/<scenario>/triage/`, together with the kernel log lines of that run (segfaults).
- **Mapping.** binCFI reports original addresses, so the module bases from that run turn each address into a
  module and an offset in the original file.
- **What it records for each violation:**
  - the site and the target, as module + offset and the function they fall in;
  - binCFI's label for the site (`bincfi sites` on the store copy);
  - the original code before the site and at the target;
  - a **likely cause**.
- **How the likely cause is chosen:**
  - first, a site already listed in `expected/signatures.tsv`, which attributes it to its case;
  - otherwise, rules on the shape of the code:
    - a retpoline or return thunk: C25 class;
    - an indirect jump to a case label in the same function, whose table base is in a caller-saved register
      kept across a call: C24 class (GCC -fipa-ra);
    - other unrecognized jump tables;
    - a target that starts a function missing from the CALL table;
    - a target in the middle of a function;
    - a target in no module (JIT, vDSO, a corrupted pointer);
    - a return that went elsewhere (stack switch, longjmp, signal frame).
- **A hint, not a verdict.** The likely cause is a hint, and the code shown with it lets a reader confirm it.
- **Results from before triage.** These have no triage run: `./bce triage <v> --rerun` runs those scenarios again.

**After the report:**
- **A new failure you have explained.** Append `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`.
  If the site should be recognized automatically next time, add a line to `expected/signatures.tsv`.
- **Rewrite the report.** `NORUN=1 ./bce test <v> cover; ./bce func <v> --report-only`.
- **A fix.** "Known failures that now pass" lists it, and the catalog repro turns NOT-SEEN.

## 13. Per-PR evaluation on GitHub Actions (`.github/workflows/`)

Every merged binCFI PR is evaluated on GitHub's hosted runners (`ubuntu-24.04`: 4 cores, 16 GB, free for this
public repo). The unit is the PR's merge commit, never single commits. Performance is not measured there: shared
runners give no stable numbers.

| Workflow | What | Which PRs | Jobs |
|---|---|---|---|
| `check` (`check.yml`) | this repository's own checks, `lib/ci/check.sh` (30 s; run it locally before a push): `bash -n` and shellcheck (errors) on every script, py_compile and ruff (errors) on the Python, actionlint with shellcheck on the workflows, every cover app sources and defines scenarios, `record.py` on the real results in `lib/ci/test/`, the Push steps' messages, no personal paths | every push to `main` and every PR (not the record jobs' pushes) | one, outside the `bincfi-eval` group |
| `cloud` (`cloud.yml`) | the `cloud` group (18 programs, 101 scenarios), `bce func --groups cloud --repro none` | the 2 oldest merged PRs not in `results/cloud.tsv` | one per PR, 2 at once, swap 8 GB |
| `functionality` (`func.yml`) | `bce func` over `paper`, `light`, `heavy` (+ the 10 default repros) | the newest merged PR not in `results/functionality.tsv`; older untested ones are recorded as superseded | one per group, 2 at once; swap paper 24 GB (libLLVM), light and heavy 8 GB |

- **Order.** `cloud` runs hourly (`7 * * * *`); `functionality` weekly, Saturday 10:00 UTC (`0 10 * * 6`; about 3 h,
  so not after every PR: a regression it finds lies in that week's PRs, which the button can bisect). Both share the
  concurrency group `bincfi-eval`, so they never run beside each other, and the eval never holds more than 2 of
  the organization's 20 job slots (binCFI's own CI uses the rest). A tick with no new PR ends in under a minute.
  With no row yet, a workflow tests only the newest merged PR (no backfill); an older PR can be run with the
  button (`pr` input). GitHub turns off a public repository's schedules after 60 days without a commit: if
  binCFI merges nothing for that long (so nothing is recorded), turn `cloud` back on in the Actions tab.
- **The job** (`eval-job.yml`, reused by both):
  1. `lib/ci/runner-setup.sh pre`: optional disk clean-up (unused toolchains), swap (`lib/ci/swap.sh`: the
     filesystem with the most room, never leaving less than 10 GB; it says so in the summary when it has to
     shrink, and stops if it falls below the job's minimum), Ubuntu's archive as the only apt source, the image's
     preinstalled copies of the programs under test removed, kernel settings (dmesg, user namespaces), services
     never started by package installs;
  2. `lib/ci/memwatch.sh`: memory, swap and the largest process every 5 s, into `mem.log`;
  3. `lib/ci/bootstrap.sh <group>`: the group's Ubuntu packages, MariaDB's `.deb` files into `root/`, pyapp's venv,
     sshclang, the repros' Go and numpy; package versions into `versions.txt`. On a machine that has everything,
     it changes nothing;
  4. `runner-setup.sh post`: AppArmor complain mode for mysqld, named, squid and unbound (binCFI #36: their
     profiles attach by the program's path, which is the loader under binCFI);
  5. `bce add f<sha6> <sha>` from a full clone of binCFI, then `bce func`;
  6. `lib/ci/result.py`: the job's verdict (`PASS`, `PASS (known failures only)`, `NEW FAILURES n`,
     `INCOMPLETE (n skipped)`, `OOM (<process>)`, `COULD NOT RUN`), with peak memory and swap; the job turns red
     on anything but PASS, and GitHub e-mails;
  7. `runs/f<sha6>/` is uploaded as an artifact, kept 90 days.
- **Recording** (`lib/ci/record.py`, `lib/ci/push-results.sh`): one row per PR in `results/cloud.tsv` /
  `results/functionality.tsv`, rendered as `results/cloud.md` / `results/functionality.md` (newest first, linking
  the report and the run), and the full report `results/reports/<PR>-cloud.md` / `<PR>-func.md`, committed by
  `github-actions[bot]`. These are the permanent record; the run page and artifacts expire.
- **By hand:** Actions → cloud or functionality → Run workflow, with a PR number or a commit. `record: false` is a
  trial run that writes nothing to `results/`. From a shell: `gh workflow run cloud.yml -R bincfi/bincfi-eval -f pr=33`.
- **Which PR comes next:** `python3 lib/ci/pick.py --results results/cloud.tsv --oldest --max 2 --dry-run`
  (`--last-pr N` pretends N was the last tested).
- **What the runner differs in from this machine:** no Docker images or other roots (deferred, for disk); the
  programs come from Ubuntu 24.04's archive at the run's date, so a package update can change a result. Compare
  `versions.txt` between two runs before blaming binCFI.
