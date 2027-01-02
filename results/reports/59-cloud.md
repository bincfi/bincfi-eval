# Cloud software coverage (the `cloud` group): binCFI [#59](https://github.com/bincfi/binCFI/pull/59) Docs: when to use the per-user and the system bincfid

- merge commit: [`8569be8`](https://github.com/bincfi/binCFI/commit/8569be8f5e8067507bb9c71344a2af523daa3b4c) (merged 2027-01-01T06:52:00Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53224030390 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14329 MB | 4087 MB |

# binCFI functionality report: f8569be

| | |
|---|---|
| binCFI | `8569be8 Merge pull request #59 from bincfi/docs/two-services (2026-12-31)` |
| variant | `f8569be` (store `v/f8569be/store`, loader `~/bce-f8569be`) |
| scenarios | `bce test f8569be cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-02T01:23:42+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-cloud on f8569be (2027-01-02T01:23:41+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 44m09s exit 0; total 44m09s finished 2027-01-02T01:23:42+00:00 |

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
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m33s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m12s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m00s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m26s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m19s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m00s |
| cloud | node | 8 | PASS 8 | 20 (0) | 3m59s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m15s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m29s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m43s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 1m48s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 18m36s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m34s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m27s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f8569be/cover/latest.tsv`; the suite comparison: `runs/f8569be/cover-cloud.diff`; prewarm log: `runs/f8569be/cover/cover.log`.
- One scenario: `runs/f8569be/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f8569be/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f8569be cover-cloud` re-compares and `./bce func f8569be --report-only` rewrites this report.
