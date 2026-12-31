# bincfi-eval

[![cloud](https://github.com/bincfi/bincfi-eval/actions/workflows/cloud.yml/badge.svg)](results/cloud.md)
[![functionality](https://github.com/bincfi/bincfi-eval/actions/workflows/func.yml/badge.svg)](results/functionality.md)
[![check](https://github.com/bincfi/bincfi-eval/actions/workflows/check.yml/badge.svg)](lib/ci/check.sh)

An independent evaluation of [binCFI](https://github.com/bincfi/binCFI), the control-flow integrity rewriter for x86-64 ELF programs. Every test runs a real program twice, once as the original and once protected by binCFI. The two runs must behave the same.

- The evaluation never writes to the binCFI repository. It builds each binCFI version it tests from a git ref, as a *variant*.
- One driver, `bce`, runs everything:
  - the programs' own test suites;
  - coverage scenarios for real-world software;
  - benchmarks;
  - repros of the known failures;
  - reports.

[RUNBOOK.md](RUNBOOK.md) is the full manual; this page is the quick start.

## Requirements

- x86-64 Linux. The evaluation was developed on Ubuntu 24.04 (glibc 2.39). binCFI itself supports glibc 2.28 and later.
- [uv](https://docs.astral.sh/uv/), to build binCFI variants. Also git, gcc and binutils.
- `sudo`, only to install the packages the coverage scenarios test (`apt-get`), with their services disabled.
- A checkout of binCFI at `~/claude-projects/binCFI`, or another one given with `BCE_SRC=<dir>`.
- About 30 GB of disk for variants, stores and upstream test trees. A fresh variant's first full prewarm needs about 18 GB of memory plus swap, because rewriting libLLVM 20 is large.

## Quick start

```bash
cd ~/bincfi-eval
./bce status                     # variants, what is built, the last results
./bce add new <git-ref>          # a binCFI version to test (any commit, branch or tag)
./bce build new all              # its protected binaries and store            (~13 min)
./bce test new quick             # nginx memcached haproxy apache pyapp rust     (~3 min)
./bce test new all               # + redis pg php cpython mariadb, and cover    (~40 min + cover)
./bce cover new cloud            # coverage scenarios of one group, or one app: ./bce cover new valkey
./bce perf new                   # benchmarks, original vs new                   (~19 min)
./bce repro new                  # which catalogued failures still reproduce     (~10 min)
./bce report new                 # writes runs/new/SUMMARY.md
./bce func --ref <git-ref>       # functionality test + triage + repros + report in one command
```

`./bce help` lists every command.

## What is tested

| Kind | Command | What it runs |
|---|---|---|
| Functional suites | `bce test <v> <suite>` | the projects' own test suites, against Ubuntu's binaries: nginx-tests, Redis `runtest`, PostgreSQL regression/isolation/contrib, MariaDB mtr, memcached `t/`, HAProxy reg-tests, PHP run-tests, CPython regrtest, plus checks of Apache + PHP-FPM, a FastAPI service and two Rust tools |
| Coverage scenarios | `bce cover <v> <group or app>` | `cover/<app>.sh`: scripted use of real programs, each compared original vs protected. Groups: `light` (command-line tools), `heavy` (tshark, gcc), `paper` (the Bin-CFI paper's programs), `cloud` (cloud software that runs under binCFI) |
| Benchmarks | `bce perf <v>` | Redis, nginx, MariaDB + memcached, PostgreSQL, PHP + Python, start-up time and memory |
| Failure catalog | `bce repro <v>` | one repro per known failure, `repros/Cxx-*/repro.sh`; explained in [repros/CATALOG.md](repros/CATALOG.md) |

`bce cover` and `bce test` also run as suites: `bce test <v> cover-cloud` runs the `cloud` group.

## Results of every merged binCFI PR

GitHub Actions evaluates each merged binCFI PR (its merge commit) on Ubuntu 24.04 runners:

- **[results/cloud.md](results/cloud.md):** the `cloud` group, 18 programs and 101 scenarios. It runs hourly, on
  the next untested PRs.
- **[results/functionality.md](results/functionality.md):** `bce func` over the `light`, `heavy` and `paper`
  groups, plus the catalog repros. It runs weekly (about 3 hours), on the newest
  untested PR.

Each row links its full report (`results/reports/<PR>-cloud.md`, `<PR>-func.md`) and the run, whose logs are
kept 90 days. RUNBOOK section 13 explains the workflows. Performance is measured only locally (`bce perf`).

## Reading results

Local runs write under `runs/<variant>/`, which isn't tracked in git:

1. `runs/<v>/SUMMARY.md` or `runs/<v>/FUNCTIONALITY.md` first.
2. A suite marked NEW: the `## NEW` section of `runs/<v>/<suite>.diff`.
3. A coverage scenario: `runs/<v>/cover/<app>/<scenario>/diff`.

The original programs' failures are stored in `baseline/`, and explained protected-only failures in `expected/`. A failure is NEW only if neither explains it.

## Layout

| Path | What |
|---|---|
| `bce`, `lib/` | the driver and its libraries (variants, suites, coverage engine, perf, triage, reports) |
| `cover/` | coverage scenarios, one file per program |
| `baseline/`, `expected/`, `variants/` | the originals' failures, explained failures, variant definitions |
| `perf/`, `ov/` | benchmarks; overhead analysis and ablation variants |
| `repros/`, `issues/`, `results/` | failure catalog and repros, issue write-ups, reports |
| `work/<app>/` | per-program scripts and configs. Upstream test trees placed there aren't tracked |

The git repository holds only the project's own files, listed by the allowlist in `.gitignore`. Built variants, stores, extracted packages, upstream trees and run outputs stay local.

## License

BSD 2-Clause, the same as binCFI ([LICENSE](LICENSE)).
