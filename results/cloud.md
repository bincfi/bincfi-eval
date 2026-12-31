# Cloud software coverage (the `cloud` group)

One row per merged binCFI pull request, tested on GitHub's ubuntu-24.04 runners with Ubuntu 24.04's packages (`.github/workflows/`, RUNBOOK section 13). Newest merge first.

| merged | PR | title | commit | verdict | PASS | report | run |
|---|---|---|---|---|---|---|---|
| 2026-12-31 04:55 | [#42](https://github.com/bincfi/binCFI/pull/42) | Fix false shadow stack violations in retpolines (Clang, GCC and lld) | `f6069cb` | cloud: NEW FAILURES 1 | 97/98 | [report](reports/42-cloud.md) | [run](https://github.com/bincfi/bincfi-eval/actions/runs/52912860112) |
