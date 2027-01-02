# Cloud software coverage (the `cloud` group): binCFI [#60](https://github.com/bincfi/binCFI/pull/60) Docs: returns no longer fall back to the RET table (M5d)

- merge commit: [`1a27e0d`](https://github.com/bincfi/binCFI/commit/1a27e0dbfd2046177c420e47f5dbdb1a99d7dae3) (merged 2027-01-01T19:30:23Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53267485953 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14270 MB | 3875 MB |

# binCFI functionality report: f1a27e0

| | |
|---|---|
| binCFI | `1a27e0d Merge pull request #60 from bincfi/docs/strict-returns (2027-01-01)` |
| variant | `f1a27e0` (store `v/f1a27e0/store`, loader `~/bce-f1a27e0`) |
| scenarios | `bce test f1a27e0 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-02T08:26:51+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-cloud on f1a27e0 (2027-01-02T08:26:51+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 44m15s exit 0; total 44m15s finished 2027-01-02T08:26:51+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m46s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m29s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m32s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m32s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m12s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 1m59s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m26s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m18s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m00s |
| cloud | node | 8 | PASS 8 | 20 (0) | 3m58s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m16s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m30s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m47s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 1m48s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 18m41s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m34s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m27s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f1a27e0/cover/latest.tsv`; the suite comparison: `runs/f1a27e0/cover-cloud.diff`; prewarm log: `runs/f1a27e0/cover/cover.log`.
- One scenario: `runs/f1a27e0/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f1a27e0/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f1a27e0 cover-cloud` re-compares and `./bce func f1a27e0 --report-only` rewrites this report.
