# Cloud software coverage (the `cloud` group): binCFI [#61](https://github.com/bincfi/binCFI/pull/61) Docs: list the four public images in the catalog

- merge commit: [`50a64bb`](https://github.com/bincfi/binCFI/commit/50a64bb7f26c190730c4e2188f6ba5902567265d) (merged 2027-01-01T19:34:44Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53267485953 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14161 MB | 3988 MB |

# binCFI functionality report: f50a64b

| | |
|---|---|
| binCFI | `50a64bb Merge pull request #61 from bincfi/docs/image-catalog (2027-01-01)` |
| variant | `f50a64b` (store `v/f50a64b/store`, loader `~/bce-f50a64b`) |
| scenarios | `bce test f50a64b cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-02T08:27:54+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-cloud on f50a64b (2027-01-02T08:27:54+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 45m20s exit 0; total 45m20s finished 2027-01-02T08:27:54+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `node/tls_http2`. Logs: `runs/f50a64b/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m45s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m32s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m32s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m33s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m11s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 1m59s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m27s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m16s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 0m59s |
| cloud | node | 8 | PASS 8 | 20 (0) | 5m00s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m17s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m29s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m45s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 1m48s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 18m39s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m35s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m27s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f50a64b/cover/latest.tsv`; the suite comparison: `runs/f50a64b/cover-cloud.diff`; prewarm log: `runs/f50a64b/cover/cover.log`.
- One scenario: `runs/f50a64b/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f50a64b/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f50a64b cover-cloud` re-compares and `./bce func f50a64b --report-only` rewrites this report.
