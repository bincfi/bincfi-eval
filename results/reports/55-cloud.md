# Cloud software coverage (the `cloud` group): binCFI [#55](https://github.com/bincfi/binCFI/pull/55) Retpolines: a `ret` that something else reaches is a return there (RW-11)

- merge commit: [`785ff39`](https://github.com/bincfi/binCFI/commit/785ff390f7151624dd73262751963bfdbb7944b4) (merged 2026-12-31T23:24:49Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53077145759 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14455 MB | 3885 MB |

# binCFI functionality report: f785ff3

| | |
|---|---|
| binCFI | `785ff39 Merge pull request #55 from bincfi/retpoline-two-entry (2026-12-31)` |
| variant | `f785ff3` (store `v/f785ff3/store`, loader `~/bce-f785ff3`) |
| scenarios | `bce test f785ff3 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-01T03:34:00+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on f785ff3 (2027-01-01T03:34:00+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 52m28s exit 0; total 52m28s finished 2027-01-01T03:34:00+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `pyapp/api`. Logs: `runs/f785ff3/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m51s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m56s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m35s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m36s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m24s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m22s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m28s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m45s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m07s |
| cloud | node | 8 | PASS 8 | 20 (0) | 4m25s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m27s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m49s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m50s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m02s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 23m15s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m50s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m36s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f785ff3/cover/latest.tsv`; the suite comparison: `runs/f785ff3/cover-cloud.diff`; prewarm log: `runs/f785ff3/cover/cover.log`.
- One scenario: `runs/f785ff3/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f785ff3/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f785ff3 cover-cloud` re-compares and `./bce func f785ff3 --report-only` rewrites this report.
