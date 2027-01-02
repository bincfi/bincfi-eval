# Cloud software coverage (the `cloud` group): binCFI [#63](https://github.com/bincfi/binCFI/pull/63) Docs: how 0.5.0 was tested (evaluation page)

- merge commit: [`b062fb6`](https://github.com/bincfi/binCFI/commit/b062fb6e42105256da38930167fe3553a10ad09d) (merged 2027-01-01T20:45:37Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53316172876 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14550 MB | 3956 MB |

# binCFI functionality report: fb062fb

| | |
|---|---|
| binCFI | `b062fb6 Merge pull request #63 from bincfi/docs/evaluation (2027-01-01)` |
| variant | `fb062fb` (store `v/fb062fb/store`, loader `~/bce-fb062fb`) |
| scenarios | `bce test fb062fb cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-02T16:22:44+00:00 |
| machine | AMD EPYC 7763 64-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on fb062fb (2027-01-02T16:22:43+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 64m25s exit 0; total 64m25s finished 2027-01-02T16:22:44+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `apache/tls_h2`. Logs: `runs/fb062fb/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 1m01s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 5m11s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m41s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m44s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m47s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m52s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m32s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 6m00s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m28s |
| cloud | node | 8 | PASS 8 | 20 (0) | 5m54s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m52s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 2m11s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m58s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m15s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 27m53s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 2m17s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m37s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/fb062fb/cover/latest.tsv`; the suite comparison: `runs/fb062fb/cover-cloud.diff`; prewarm log: `runs/fb062fb/cover/cover.log`.
- One scenario: `runs/fb062fb/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fb062fb/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fb062fb cover-cloud` re-compares and `./bce func fb062fb --report-only` rewrites this report.
