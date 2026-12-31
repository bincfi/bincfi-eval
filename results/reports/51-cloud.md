# Cloud software coverage (the `cloud` group): binCFI [#51](https://github.com/bincfi/binCFI/pull/51) Test retpolines at scale: corpus configurations and inline thunks

- merge commit: [`f3e9e49`](https://github.com/bincfi/binCFI/commit/f3e9e49c3537d18a36858c66625ce9d2f230b531) (merged 2026-12-31T06:05:23Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/52980749985 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14513 MB | 3701 MB |

# binCFI functionality report: ff3e9e4

| | |
|---|---|
| binCFI | `f3e9e49 Merge pull request #51 from bincfi/retpoline-corpus (2026-12-30)` |
| variant | `ff3e9e4` (store `v/ff3e9e4/store`, loader `~/bce-ff3e9e4`) |
| scenarios | `bce test ff3e9e4 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-31T15:14:17+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on ff3e9e4 (2026-12-31T15:14:17+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 51m15s exit 0; total 51m15s finished 2026-12-31T15:14:17+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m53s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m59s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m35s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m37s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m24s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m19s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m29s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m51s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m07s |
| cloud | node | 8 | PASS 8 | 20 (0) | 4m32s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m27s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m45s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m49s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m00s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 22m00s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m52s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m35s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/ff3e9e4/cover/latest.tsv`; the suite comparison: `runs/ff3e9e4/cover-cloud.diff`; prewarm log: `runs/ff3e9e4/cover/cover.log`.
- One scenario: `runs/ff3e9e4/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-ff3e9e4/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test ff3e9e4 cover-cloud` re-compares and `./bce func ff3e9e4 --report-only` rewrites this report.
