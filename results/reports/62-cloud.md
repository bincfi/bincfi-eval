# Cloud software coverage (the `cloud` group): binCFI [#62](https://github.com/bincfi/binCFI/pull/62) Remove the GHCR image publisher; bincfi-images publishes the images

- merge commit: [`7df6b84`](https://github.com/bincfi/binCFI/commit/7df6b841acd1a15cbb8fa20b2bd0ca12fb271d0f) (merged 2027-01-01T20:30:39Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53316172876 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14448 MB | 3664 MB |

# binCFI functionality report: f7df6b8

| | |
|---|---|
| binCFI | `7df6b84 Merge pull request #62 from bincfi/remove-image-publisher (2027-01-01)` |
| variant | `f7df6b8` (store `v/f7df6b8/store`, loader `~/bce-f7df6b8`) |
| scenarios | `bce test f7df6b8 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-02T16:19:58+00:00 |
| machine | Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on f7df6b8 (2027-01-02T16:19:58+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 61m47s exit 0; total 61m47s finished 2027-01-02T16:19:58+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `apache/tls_h2`. Logs: `runs/f7df6b8/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m58s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 5m03s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m39s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m43s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m40s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m48s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m32s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 5m42s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m25s |
| cloud | node | 8 | PASS 8 | 20 (0) | 5m36s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m48s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 2m07s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m53s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m12s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 26m46s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 2m08s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m37s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f7df6b8/cover/latest.tsv`; the suite comparison: `runs/f7df6b8/cover-cloud.diff`; prewarm log: `runs/f7df6b8/cover/cover.log`.
- One scenario: `runs/f7df6b8/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f7df6b8/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f7df6b8 cover-cloud` re-compares and `./bce func f7df6b8 --report-only` rewrites this report.
