# Cloud software coverage (the `cloud` group): binCFI [#58](https://github.com/bincfi/binCFI/pull/58) Make bincfid work on a Python without os.pidfd_open

- merge commit: [`74ab741`](https://github.com/bincfi/binCFI/commit/74ab741abbc4167b8260abb6d29cee17faa699a0) (merged 2027-01-01T06:46:02Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53183256537 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14372 MB | 3635 MB |

# binCFI functionality report: f74ab74

| | |
|---|---|
| binCFI | `74ab741 Merge pull request #58 from bincfi/fix/pidfd-open (2026-12-31)` |
| variant | `f74ab74` (store `v/f74ab74/store`, loader `~/bce-f74ab74`) |
| scenarios | `bce test f74ab74 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-01T19:55:44+00:00 |
| machine | AMD EPYC 7763 64-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on f74ab74 (2027-01-01T19:55:44+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 63m58s exit 0; total 63m58s finished 2027-01-01T19:55:44+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m58s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 5m13s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m39s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m44s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m44s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m56s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m33s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 5m56s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m27s |
| cloud | node | 8 | PASS 8 | 20 (0) | 6m00s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m52s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 2m09s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m55s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m15s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 27m44s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 2m15s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m38s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f74ab74/cover/latest.tsv`; the suite comparison: `runs/f74ab74/cover-cloud.diff`; prewarm log: `runs/f74ab74/cover/cover.log`.
- One scenario: `runs/f74ab74/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f74ab74/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f74ab74 cover-cloud` re-compares and `./bce func f74ab74 --report-only` rewrites this report.
