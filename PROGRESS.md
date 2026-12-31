# Progress

> The project's decisions and current state. Read it at the start of a session; update it with every commit that changes a decision or a result. Newest state first; decisions are dated and kept.

_Last updated: 2026-12-30._

## Current state (2026-12-30)

- **Per-PR evaluation on GitHub Actions** (plan approved 2026-12-28; RUNBOOK section 13). Workflows `cloud` and `functionality` are in the repo; automatic triggers on from 2026-12-30 (the user saw the probe numbers): `cloud` hourly per PR; `functionality` weekly, Saturday 10:00 UTC (user, 2026-12-30: about 3 h a run, and it held the shared group, so cloud waited). The record jobs' condition was `inputs.record != false`, which skips on a schedule (null and false compare as 0); it now records every automatic run. With no row yet, `cloud` starts at the newest merged PR (#40 on 2026-12-30). Skipping docs-only PRs was considered and dropped: 0 of binCFI's 29 merged PRs changed only docs (every one also touched code, `pyproject.toml`/`uv.lock`, CI or tests); with CI and tests counted as docs, 4 of 29. Probes at PR #33 (`d5d3b9d`), `record: false`:
  - Probe 1: `bce add` refused, because `variants/fd5d3b9.conf` is committed. The job now drops it in its throwaway checkout. `aa-complain` stopped on the image's conflicting firefox profiles; the job now uses `apparmor_parser -r -C` per profile.
  - Probe 2 (88 min; 4 cores, 15.6 GB RAM, 85 GB free on `/`; peak 14.7 GB used and 3.2 GB swap): 81/98 PASS. 16 JIT/VIOLATION verdicts came from `bincfi jit enable --store S PROG` being refused ("unrecognized arguments") on Python 3.12.0-3.12.6 and 3.13.0 (bisected with uv; fixed in 3.12.7 and 3.13.1). Ubuntu 24.04's own Python is 3.12.3, which uv uses on the runner; here uv picks its managed 3.12.16. Measured on fd5d3b9's CLI with `/usr/bin/python3.12`: `jit status --store S PROG` fails, `jit status PROG --store S` works. bincfi's docs show only `jit enable PROG`; binCFI's CI uses setup-python's latest 3.12, so it never sees this. `lib/cover.sh` now puts `--store` last. Filed as binCFI #38 (2026-12-29).
  - The 17th, `apache/static_mods` BROKEN: `h ... | head -8` raced into "echo: write error: Broken pipe". The Actions runner and Claude Code both start children with SIGPIPE ignored (`SigIgn` bit 0x1000), which bash cannot undo. `bce` now re-runs itself under `env --default-signal=PIPE`, as from a terminal; this machine had been winning the race.
  - Probe 3 (fixes in): **98/98 PASS**, as locally. Job 57 min (cover 54 min, a fresh store). The runner confirmed both causes: steps inherit SIGPIPE ignored, the variant's venv is Python 3.12.3. Peak 14.7 GB used + 3.2 GB of 4 GB swap (one rewrite at 10.3 GB, 1.5 GB left available), so cloud's swap went to 8 GB.
  - Functionality probe 1 (`func.yml`, PR #33): **light: PASS (known failures only)**, 206/213 PASS with the 7 known (50 min; peak 15.6 GB used + 2.6 GB swap). **paper:** 2 new of 33 run (103 min; libLLVM 20's rewrite for gedit's Mesa peaked at 10.8 GB, 4 GB of 24 GB swap; no OOM); the 21 known failures are the expected C24, C25 and PCRE2-JIT ones. **heavy:** the runner died after 80 min ("lost communication with the server"; no log, no artifact).
    - `evince/thumbnailer`: the **original** failed (exit 254, no thumbnails) under Ubuntu's enforced AppArmor profile for evince-thumbnailer, while the protected one ran unconfined: the profile attaches by path, which under binCFI is the loader. This measures #36's AppArmor point, which so far was only reasoned (WSL2 has no AppArmor). The CI now puts every profile in complain mode, as the eval machine has none.
    - `lyx/gui_edit_convert`: the edited-screen screenshot differs, with one JIT refusal (engine not named); lyx passed locally with no JIT message. Screenshots of failed scenarios now go in the artifact.
    - heavy: bce now runs in a cgroup with `memory.high` = RAM - 2.5 GB, so it is pushed to swap before the runner agent starves (tested here: a 600 MB allocation under a 200 MB high stayed at 200 MB, no OOM kill); heavy gets 24 GB swap. The runner image has Clang 16-18 and `ld.bfd` loads every plugin in `/usr/lib/bfd-plugins`; the job now logs them.
  - Functionality probe 2 (paper and heavy, 2026-12-29): **heavy: PASS 10/10** (48 min; peak 17.8 GB used + swap, `memory.high` reached 5323 times, no OOM). **paper:** 1 new (131 min; peak 20.9 GB of 39.6 GB; the cgroup kept 1.5 GB for the runner; no OOM); `evince/thumbnailer` PASS with AppArmor in complain mode. Runner: bfd plugins LLVMgold-16/17/18, libLLVM 16-20.
    - `wireshark/live_capture` was SKIP on the runner (no `wireshark` group: the noninteractive install answers no to install-setuid). Bootstrap now preseeds yes, as on this machine; it then ran (JIT, same behaviour, as known).
    - `lyx/gui_edit_convert`: a diagnosis run (`lib/ci/diag.sh`, func.yml's `scenarios` input, 3 rounds) showed the **original against itself** differing too (the text cursor drawn or not, 85 pixels). Cause: the runner sets `XDG_CONFIG_HOME=/home/runner/.config`, so Qt and GTK did not read the no-blink settings `cv_gui` writes under the scenario's HOME. Reproduced here with it set (PASS, NONDET, PASS); `lib/cover-rt.sh` now unsets the `XDG_*_HOME` variables: 4/4 PASS here, 6/6 on the runner (3 original-vs-original, 3 against protected). The PCRE2 JIT request by `/usr/bin/lyx` that appeared only on the runner (identified with the new `syslog.procs`, which names each note's sender) went away with it too.
  - Recorded functionality run at #33 (run 52580225640, 2026-12-29): **PASS, 228/257**: light 206/213, heavy 10/10, paper 12/34, known failures only (`results/functionality.md`, `results/reports/33-func.md`). Peak swap: light 5.8 GB, heavy 3.7 GB, paper 8.2 GB; no OOM.
  - The repository's own checks (`check.yml`, `lib/ci/check.sh`, about 30 s) run on every push to main and every PR, and locally before a push: shellcheck and `bash -n` on the scripts, ruff (errors) on the Python, actionlint on the workflows, every cover app's scenarios load, `record.py` and the Push steps on the PR #33 results in `lib/ci/test/`, no personal paths. Each check failed on a planted break. They found func.yml's Push step a plain scalar (YAML takes ` #` for a comment); fixed on main first, so the recorded run could push.
- **Latest binCFI evaluated:** variant `fd5d3b9` = main `d5d3b9d` (code identical to v0.3.0).
- **Cloud group** (`bce cover fd5d3b9 cloud`, 2026-12-28): 17 apps, 98 scenarios, all PASS on main d5d3b9d: valkey, redis, memcached, nginx, haproxy, apache (+ php-fpm), postgresql, mysql, mariadb, wordpress (PHP JIT opted in), node (V8 opted in), bind9, unbound, squid, imagemagick, pyapp, ssh.
  - ssh is in `light` too (an app in two groups runs once). python3 is not in `cloud`: its `perf_trampoline` scenario (`python3 -X perf`) needs `bincfi jit enable` (documented JIT verdict); Python as a service is pyapp.
  - Added in this round (each PASS twice on the original, then on `fd5d3b9`): redis (the valkey scenarios on Redis 7.0), memcached (6 scenarios), nginx (6 scenarios, with its 5 dynamic modules; the protected worker maps only store objects, checked 2026-12-28), postgresql (6 scenarios with `jit=off`, llvmjit.so left out of the prewarm (C02); a protected backend that loaded pgcrypto and hstore maps only store objects).
  - mariadb (5 scenarios) runs from the extracted `root/` (its package conflicts with MySQL's): every compiled-in default path (plugins, charsets, messages: MySQL's on this machine) is given into `root/`; a protected mariadbd with the ed25519 and file_key_management plugins maps only store objects.
  - haproxy (5 scenarios), opted in to PCRE2's JIT as deployed (`CV_JIT`); backends are `cover/srv/echo.py`. After a master-worker reload, the re-executed master and the new worker still run under the loader with only store objects (checked 2026-12-28).
  - apache (4 scenarios): the event MPM through mod_proxy_fcgi to two PHP-FPM pools; php-fpm opted in to PCRE2's JIT as deployed (opcache's JIT is off by default). FPM's USR2 reload re-executes it: the new master and children still run under the loader with only store objects. `process_control_timeout` is set, as in production: without it the original itself fails requests in flight during a reload.
  - Process names under the loader: filed as binCFI issue #36 (2026-12-28). Measured on d5d3b9d: under `bincfi run` and for followed children, `/proc/PID/comm` and `/proc/PID/exe` (read by another process) name the loader, so `pgrep -x`, `pidof`, `ps -C`, `killall` and `start-stop-daemon --name/--exec` miss protected processes. Ubuntu's `/etc/init.d/nginx rotate|reload|status` fail (logrotate's `invoke-rc.d nginx rotate` runs that script even under systemd), and the redis/memcached-style `stop --oknodo --exec` exits 0 without stopping. nginx's master title is lost from `ps` (only the loader path shows); php-fpm's master title is cut after its re-exec; PostgreSQL's titles keep, with the loader path in front. AppArmor profiles attached by path (mysqld, named, squid, unbound) would not attach: reasoned, not measured (AppArmor is off in WSL2). The process's own `readlink /proc/self/exe` is right (M5). The cover scenarios pass because they signal by pid.
  - pyapp (3 scenarios): FastAPI on uvicorn with 2 workers (uvloop, httptools, websockets) on python3.12, its own app `cover/srv/pyapp.py` (the functional suite's `work/py` is untouched). Its venv `work/pyapp/venv` is made by `cover/srv/mkpyvenv.sh` from exact versions (no numpy: C15); without it the app is SKIP. The spawned workers run under the loader with only store objects.
  - PostgreSQL's `/usr/bin` clients are Debian's Perl `pg_wrapper`: the scenario calls the real ones in `/usr/lib/postgresql/16/bin`, or it would protect Perl instead.
- **varnish** (3 scenarios) joined `cloud` on 2026-12-30, on main f6069cb: prewarmed, then wait mode (`CV_WAIT`, RUNBOOK section 11), since each VCL is a new `vgc.so` (C14, issue #34). PCRE2's JIT opted in for varnishd and varnishlog. Manager and cache child run with only store objects, both `vgc.so` copies included, also after `vcl.load`. Not covered: the unix jail of Ubuntu's service, which still fails in wait mode (another user cannot reach root's `bincfid`).
- **In no group** (it doesn't run under binCFI; run by name: `bce cover <v> ffmpeg`):
  - ffmpeg: a false violation in dav1d's AV1 decoder, and libx264 and libx265 silently encode different output (issue #35).
  - Their lines in `expected/cover.known` stay, so a by-name run shows them as known.
- **Originals' baseline:** `cover-cloud` 98 of 98 scenarios PASS (2026-12-28), adopted: `baseline/cover-cloud.fails` is empty. The run before showed `mysql/tools` failing on the original: the clients used mysqld's Unix socket before it existed (the scenario waited only for the TCP port); mysql.sh and mariadb.sh now wait for the socket too (3 of 3 PASS after).
- **Valkey flakes fixed** (154bb83): `cluster` now waits until every node agrees on the slots; `acl_tls` keeps the `s_client` lines that are always printed. 5 of 5 runs PASS after the fix.
- **Open binCFI issues from this evaluation:**
  - #19 (C24, jump tables with `-fipa-ra`), #20 (C25, retpolines), #27 (C09, Go disassembly gap), #28 (C15, numpy AVX-512 FP16), #31 (C23, prewarm of a copy), #34 (C14, Varnish), #35 (FFmpeg), #36 (process names and `/proc/PID/exe` under the loader; AppArmor point measured on the runner, commented 2026-12-29), #38 (`jit ... --store S PROG` on Python < 3.12.7, filed 2026-12-29).
  - #29 (C16) and #30 (C21) are closed.
- **Done:** the cloud coverage round (plan approved 2026-12-28): 8 new apps, ssh added, varnish and ffmpeg out of every group, rebaselined, RUNBOOK section 11 updated.

## Next steps

1. Watch for the unbound `local_zones` flake (once in many runs; not seen in the last 98/98 baseline run).
2. With the user's go-ahead: root-cause #35's silent miscomputations (x264 `quant_trellis_cabac` with CABAC + trellis; x265's AVX2 kernels) in the binCFI-pr worktree.
3. Later, the CI for hardened images (decisions below). Then Docker's official-image tests per build, plus the missing upstream suites (Apache httpd-tests, PostgreSQL TAP tests).

## Decisions

### 2026-12-28

- **Per-PR evaluation on GitHub Actions** (user):
  - GitHub-hosted `ubuntu-24.04` runners on the Free plan, with the repo public; no self-hosted runner.
  - Scope: the `cloud` group (Ubuntu 24.04 packages only; official Docker images deferred, for disk) and the functionality test (`bce func`: light, heavy + default repros, paper) as a second workflow over the same job. **No performance evaluation in CI.**
  - Unit: a merged binCFI PR (its merge commit), checked hourly; never single commits.
  - Order: `cloud` first with `max-parallel: 2`, then `functionality` with `max-parallel: 2`, never beside each other (shared concurrency group).
  - Swap sized for libLLVM: paper 24 GB (stops below 20), light and heavy 8 GB, cloud 4 GB (8 GB after the probe), never leaving less than 10 GB of disk. The 14 GB disk GitHub documents is a floor: binCFI's own CI logs showed about 86 GB free on `/`.
  - Reports stay in the repo: `results/{cloud,functionality}.md` and `results/reports/<PR>-{cloud,func}.md`.
- **Cloud targets.**
  - Tier 1: nginx, Redis/Valkey, PostgreSQL, MariaDB/MySQL, Apache httpd, PHP-FPM/WordPress, memcached, HAProxy.
  - Tier 2: Node.js, Python services, OpenSSH, BIND 9, Unbound, Squid, ImageMagick, FFmpeg, Varnish.
  - Those missing from bce got cover scenarios in the `cloud` group: valkey, mysql, wordpress, node, bind9, unbound, squid, varnish, imagemagick, ffmpeg.
- **The `cloud` group holds only software that currently runs under binCFI:**
  - every scenario PASSes protected on the latest main;
  - software that doesn't run is in no group, its script kept and runnable by name, with an issue filed;
  - other groups are unchanged.
- **Varnish and FFmpeg** are filed as #34 and #35 and taken out of `cloud`. (Varnish is back since 2026-12-30, prewarmed and in wait mode: user.)
- **Cloud scenarios use the distribution's packages** (`apt-get`, services disabled). They are deployment-shaped integration tests. Release-grade evidence stays with the upstream test suites (the functional suites).
- **Release-test alignment, planned for CI:**
  - every hardened-image build: Docker's official-image tests and our cover scenarios;
  - nightly: the upstream suites.
- **Hardened images** (for the later CI work):
  - they follow the release image's own rootfs (programs, libraries, glibc, `ld.so`), never an assumed Ubuntu;
  - an image whose own glibc is outside binCFI's supported range (2.28–2.44, x86-64) is refused with a clear message, and nothing is published for it;
  - musl/Alpine and static images are out of scope.
- **This directory is a git repository** holding only the project's own files: docs, scripts including `bce`, and the files `bce` reads.
  - `.gitignore` is an allowlist.
  - License: BSD 2-Clause, as binCFI.
  - `HANDOVER.md` stays local (it holds personal details).
  - Remote (2026-12-28, user): `github.com/bincfi/bincfi-eval`. It was made public for about 10 minutes on 2026-12-28 without the user's approval and made private again; later that day the user agreed to make it **public**, for free GitHub-hosted runners. Visibility changes only on the user's explicit word. Local absolute paths were scrubbed from every commit (history rewritten): `work/apache/conf/*` hold `@EV@`, which `lib/suites.sh` and `work/apache/start.sh` fill with the eval root at run time; `bce add --worktree` writes `~` for `$HOME` in variant headers. Keep tracked files free of `/home/<user>` paths.
  - PRs: branches in the org repo (no fork needed with write access).
  - README.md, CLAUDE.md and PROGRESS.md were added for co-development with Claude.
- **Cloud scenarios, choices made within the plan:**
  - A new app joins `cloud` only after it PASSes twice on the original and once on the latest main, and after its protection is checked in the running processes (store objects only, also after reloads and re-execs).
  - JIT opt-in (`CV_JIT`) only where the deployed configuration uses a JIT: haproxy's and php-fpm's PCRE2. PostgreSQL runs `jit=off` (C02); python3 is not opted in for `-X perf`, so it stays out of `cloud`.
  - Production settings where the original itself fails without them: php-fpm's `process_control_timeout`.
  - The Python service has its own app and venv (`cover/srv/pyapp.py`, `work/pyapp/venv`); the functional suite's `work/py` is untouched.

### 2026-12-27

- Re-checked every catalog case on main `abd7f85` (variant `fabd7f8`). Filed #27–#31.
- C19 (CPython perf trampolines) was not filed: it works with `bincfi jit enable`, and refusing without opt-in is by design.

### 2026-12-26

- `bce func <v>|--ref <ref>`: coverage scenarios, triage of violations and crashes, catalog repros and a report (`runs/<v>/FUNCTIONALITY.md`) in one command, so testing and reporting need no LLM.
- C24 and C25 filed as #19 and #20.

### 2026-12-25

- **Coverage scenarios** (`bce cover`):
  - kept apart from the functional suites, one file per app;
  - groups `light` and `heavy`, and `paper`: the Bin-CFI paper's programs except Firefox, with okular in place of Acrobat Reader and a 1-minute Wireshark capture in place of 20 minutes;
  - also runnable as suites: `bce test <v> cover|cover-<group>`.
- **GUI scenarios run with OpenGL on.** Rewriting libLLVM 20 needs about 18 GB, so the machine got a 32 GB swap file.

### 2026-12-24

- **`bce` harness:**
  - variants from any git ref;
  - baselines from the originals (`baseline/`, imported once by `lib/legacy-import.sh`) and explained failures (`expected/`);
  - deny mode;
  - `bce full` timed on `m5d`: 71 min.
- **Overhead analysis** of `m5d` with ablation variants (`ov/`, `results/overhead.md`).
- SPEC CPU 2017 was requested but is blocked: no suite media on the machine.

### 2026-12-23

- The evaluation started on binCFI snapshot `4c74ccc`, re-checked on `8a9fd75` (release 0.2.0). Report: `results/report.md`; catalog: `repros/CATALOG.md`.
- **Ground rules:** the binCFI repository is only read; everything lives in this directory; runs use deny mode.

## Records

### License audit before the first commit (2026-12-28)

- **237 project files** went into the first commit, plus LICENSE. They were chosen by inventory: docs, scripts and the files `bce` reads, outside data and third-party trees.
- **Markers:** no copyright or license notice from anyone else. Our own matches: make.sh's `plugin_is_GPL_compatible` symbol in a test plugin, a grep pattern in `work/rust/test.sh`, valkey.sh's description.
- **Copies:** every file was compared by hash with the upstream trees under `work/`, the extracted packages (`root/`), the binCFI snapshots and variant sources, `/etc`, `/usr/share` and `/usr/include`. The 6 matches are our own run outputs: baselines made from our result files, and C09's `main.go` equal to our `hellocrypto.go.txt`.
- **By hand:** configs and repro sources are short and hand-written. `ov/patches` holds fragments of binCFI's own BSD-2-Clause code.
- **Excluded:** `HANDOVER.md` (personal details); PostgreSQL's generated config files under `work/pg/data-*`; all run outputs and third-party trees.
- **2013 BinCFI:** only citations of the paper's experiments; no code.
- **SPDX lines:** added to 168 scripts. In `bce` the line goes after the help block, so `bce help` is unchanged.
- **Checks:** `bash -n`, a Python parse, `gcc -fsyntax-only`, `php -l`; `bce help`, `bce cover list`; `bce cover orig valkey` passed in 3 of 3 runs after a first run hit the flakes above.
