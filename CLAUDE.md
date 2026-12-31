# CLAUDE.md

> Claude Code loads this file at the start of every conversation in this directory. It holds the project's standing context. The full manual is [RUNBOOK.md](RUNBOOK.md); the decisions and the current state are in [PROGRESS.md](PROGRESS.md). Read PROGRESS.md at the start of a session and update it at the end. The per-PR results from GitHub Actions are in `results/cloud.md` and `results/functionality.md`: `git pull` first, since the workflows push to `main`.

## What this project is

An independent evaluation of binCFI (github.com/bincfi/binCFI), a static rewriter that adds control-flow integrity to x86-64 ELF programs. Each test runs a real program as the original and protected by binCFI (whole process, deny mode), and compares the two. The driver is `bce`. Each binCFI version under test is a *variant* (`variants/<name>.conf`), built from a git ref into `v/<name>/`.

## Hard rules

- **Never write to `~/claude-projects/binCFI`** (the main checkout; other sessions use it). `bce add` only reads it. Code changes to binCFI happen only in the worktree `~/claude-projects/binCFI-pr`, as PRs.
- **The latest binCFI unless a version is named:** `bce add <v> origin/main` after a fetch. Never reuse an older prebuilt variant for "the current binCFI".
- **Never run two variants' `bce cover` at once:** rewriting libLLVM peaks around 14–18 GB.
- **Stop only the processes you started**, by pid or process group. `bce` stops only the servers it started.
- **Never re-run the originals just to compare:** their results are in `baseline/`; explained protected-only failures are in `expected/`.
- **Evidence, not expectation:** state a result only after measuring it. Handle every case or refuse the whole thing; no partial support.
- **Special cases stay apart:** each failure class is one catalog case (`repros/CATALOG.md` + `repros/Cxx-*/repro.sh` + `repros/checks.tsv`). Don't fold app-specific workarounds into the general harness code.
- **Progress:** any tool or script that can run longer than about 2 s shows progress: the current item and stage.
- **Provenance:** binCFI is a clean implementation from the Bin-CFI paper (Zhang and Sekar, USENIX Security 2013). Cite the paper; never consult, copy or mention the 2013 BinCFI code (GPLv2).
- **Git:** remote `origin` is `github.com/bincfi/bincfi-eval` (public since 2026-12-28, by the user's decision, for free GitHub-hosted runners; change visibility only when the user explicitly says so. No `/home/<user>` paths or personal details in tracked files; configs use `@EV@`). Run `bash lib/ci/check.sh` before every push (check.yml runs it too). Push `main` after committing only when the user asks. Commit only the project's own files. `.gitignore` is an allowlist; update it when a new kind of project file appears, and check that `git status` shows no output or download. New scripts carry `SPDX-License-Identifier: BSD-2-Clause` (after the shebang). `HANDOVER.md` is local and stays untracked.

## Commands

```bash
./bce status | add | build | test | cover | perf | repro | report | refresh | full | baseline | triage | func
./bce cover list                         # apps, groups, scenario counts
./bce cover orig <app>                   # validate a scenario change: the original twice (orig vs orig2), all PASS
./bce cover <v> <app>[/<scenario-glob>]  # protected vs original
./bce test orig <suite> && ./bce baseline <suite>   # adopt a new baseline (after a deliberate change only)
./bce func --ref origin/main             # everything about functionality, with a report
```

If protected programs exit 127 with "loader is stale", glibc was updated: run `./bce refresh <v>` (catalog C20).

## Layout

| Tracked | |
|---|---|
| `bce`, `env.sh`, `lib/` | driver; `lib/variant.sh` (variant env), `suites.sh` (functional suites), `cover.sh` + `cover-rt.sh` (coverage engine and scenario helpers), `perf.sh`, `triage.py`, `funcreport.py` |
| `cover/<app>.sh`, `cover/srv/` | coverage scenarios; the shared HTTP/HTTPS test server and data generators |
| `baseline/`, `expected/`, `variants/` | originals' failures; explained failures (`expected/cover.known`: "GAP:" = open binCFI gap); variants |
| `perf/`, `ov/` | benchmarks; overhead analysis (`ov/patches/*.py` make ablation variants) |
| `repros/`, `issues/`, `results/` | catalog and repros; issue write-ups; reports (`results/report.md`, `findings.md` running log) |
| `work/<app>/` | per-program scripts and configs |

Local only (ignored): `v/`, `runs/`, `store*`, `root/` (extracted Ubuntu packages), `debs*`, upstream trees under `work/`, binCFI snapshots `snap/`, `tip/`, caches.

## Writing a coverage scenario

The details are in RUNBOOK section 11. In short:

- One file per app, `cover/<app>.sh`:
  - `CV_PROGS` (the programs to protect);
  - optional `CV_MANIFESTS`, `CV_PREWARM`, `CV_NOPREWARM`, `CV_JIT`, `CV_NEEDS=(http)`;
  - `cv_setup` (inputs, made once, as the original);
  - one `sc_<name>()` per scenario.
- Helpers:
  - `x` runs a program protected (its exit status goes to the rclog);
  - `xb` runs one in the background;
  - `step` labels a stage;
  - `cv_wait_port` waits for a server;
  - `cv_exit` waits for a process to end;
  - `cv_skip` skips a scenario.
- Servers listen on `$CV_PORT`/`$CV_PORT2`, or on a port from a scenario's own `freeport` helper.
- **Compared:** exit status, stdout, stderr (minus binCFI lines), the work tree's file hashes and the rclog. Normalize anything run-dependent: times, pids, ports, random ids, unordered output. A scenario must PASS on `bce cover orig <app>` (orig vs orig2) repeatedly before it counts.
- **Groups** are listed in `lib/cover.sh`. The `cloud` group holds only software that runs under binCFI on the latest main; an app that doesn't run stays in no group, with an issue filed. Protected runs use deny mode; an app that makes native code files at run time (varnish) sets `CV_WAIT` and runs prewarmed plus wait mode (RUNBOOK section 11).

## Filing a binCFI issue

Reproduce it on the latest main first, by hand, with the variant's `bincfi` and store. Then file it on bincfi/binCFI with label `bug`:

- a summary;
- exact versions: the binCFI commit, the package versions, the CPU;
- reproduce steps that run as written, with their output;
- what happens: the disassembly and `bincfi sites` for violations;
- real-world likelihood;
- a suggested fix.

Keep local paths and personal details out. Add a catalog case if it's a new class.
