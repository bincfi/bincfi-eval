# Cloud software coverage (the `cloud` group)

One row per merged binCFI pull request, tested on GitHub's ubuntu-24.04 runners with Ubuntu 24.04's packages (`.github/workflows/`, RUNBOOK section 13). Newest merge first.

| merged | PR | title | commit | verdict | PASS | report | run |
|---|---|---|---|---|---|---|---|
| 2027-01-01 19:34 | [#61](https://github.com/bincfi/binCFI/pull/61) | Docs: list the four public images in the catalog | `50a64bb` | PASS | 98/98 | [report](reports/61-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53267485953) |
| 2027-01-01 19:30 | [#60](https://github.com/bincfi/binCFI/pull/60) | Docs: returns no longer fall back to the RET table (M5d) | `1a27e0d` | PASS | 98/98 | [report](reports/60-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53267485953) |
| 2027-01-01 07:03 | [#56](https://github.com/bincfi/binCFI/pull/56) | Prepare binCFI v0.5.0 and run Docker image checks only for releases | `961f514` | PASS | 98/98 | [report](reports/56-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53224030390) |
| 2027-01-01 06:52 | [#59](https://github.com/bincfi/binCFI/pull/59) | Docs: when to use the per-user and the system bincfid | `8569be8` | PASS | 98/98 | [report](reports/59-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53224030390) |
| 2027-01-01 06:46 | [#58](https://github.com/bincfi/binCFI/pull/58) | Make bincfid work on a Python without os.pidfd_open | `74ab741` | PASS | 98/98 | [report](reports/58-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53183256537) |
| 2027-01-01 04:19 | [#57](https://github.com/bincfi/binCFI/pull/57) | Options may stand anywhere in jit, store and override commands (#38) | `968e061` | PASS | 98/98 | [report](reports/57-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53183256537) |
| 2027-01-01 03:28 | [#53](https://github.com/bincfi/binCFI/pull/53) | Node 18 and 20: allow V8's pkey_mprotect calls (WebAssembly on CPUs with protection keys) | `9bf77c5` | PASS | 98/98 | [report](reports/53-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53128443640) |
| 2027-01-01 03:25 | [#54](https://github.com/bincfi/binCFI/pull/54) | System-wide bincfid: one service for every user (packaged Varnish, #34) | `30a5a20` | cloud: NEW FAILURES 2 | 96/98 | [report](reports/54-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53128443640) |
| 2026-12-31 23:24 | [#55](https://github.com/bincfi/binCFI/pull/55) | Retpolines: a `ret` that something else reaches is a return there (RW-11) | `785ff39` | PASS | 98/98 | [report](reports/55-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/53077145759) |
| 2026-12-31 07:01 | [#52](https://github.com/bincfi/binCFI/pull/52) | PostgreSQL's LLVM JIT | `c7e4624` | cloud: NEW FAILURES 2 | 96/98 | [report](reports/52-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/52980749985) |
| 2026-12-31 06:05 | [#51](https://github.com/bincfi/binCFI/pull/51) | Test retpolines at scale: corpus configurations and inline thunks | `f3e9e49` | PASS | 98/98 | [report](reports/51-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/52980749985) |
| 2026-12-31 04:55 | [#42](https://github.com/bincfi/binCFI/pull/42) | Fix false shadow stack violations in retpolines (Clang, GCC and lld) | `f6069cb` | cloud: NEW FAILURES 1 | 97/98 | [report](reports/42-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/52912860112) |
