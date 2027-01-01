# Cloud software coverage (the `cloud` group): binCFI [#53](https://github.com/bincfi/binCFI/pull/53) Node 18 and 20: allow V8's pkey_mprotect calls (WebAssembly on CPUs with protection keys)

- merge commit: [`9bf77c5`](https://github.com/bincfi/binCFI/commit/9bf77c52fe2e968343def9b45694d15decd04e49) (merged 2027-01-01T03:28:10Z)
- verdict: **PASS**, 98 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53128443640 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | PASS | 98 | 98 | 0 | 14368 MB | 3785 MB |

# binCFI functionality report: f9bf77c

| | |
|---|---|
| binCFI | `9bf77c5 Merge pull request #53 from bincfi/v8-pkey-mprotect (2026-12-31)` |
| variant | `f9bf77c` (store `v/f9bf77c/store`, loader `~/bce-f9bf77c`) |
| scenarios | `bce test f9bf77c cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-01T11:50:58+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on f9bf77c (2027-01-01T11:50:58+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 54m11s exit 0; total 54m11s finished 2027-01-01T11:50:58+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 2; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `apache/tls_h2`, `pyapp/load`. Logs: `runs/f9bf77c/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m55s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 4m09s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m40s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m36s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m25s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m20s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m29s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 5m00s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m07s |
| cloud | node | 8 | PASS 8 | 20 (0) | 4m42s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m32s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m51s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m50s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m01s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 23m37s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m54s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m37s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f9bf77c/cover/latest.tsv`; the suite comparison: `runs/f9bf77c/cover-cloud.diff`; prewarm log: `runs/f9bf77c/cover/cover.log`.
- One scenario: `runs/f9bf77c/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f9bf77c/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f9bf77c cover-cloud` re-compares and `./bce func f9bf77c --report-only` rewrites this report.
