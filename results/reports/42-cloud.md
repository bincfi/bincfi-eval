# Cloud software coverage (the `cloud` group): binCFI [#42](https://github.com/bincfi/binCFI/pull/42) Fix false shadow stack violations in retpolines (Clang, GCC and lld)

- merge commit: [`f6069cb`](https://github.com/bincfi/binCFI/commit/f6069cbe5d6dccb8254d63fb456073610d34cd73) (merged 2026-12-31T04:55:28Z)
- verdict: **cloud: NEW FAILURES 1**, 97 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/52912860112 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | NEW FAILURES 1 | 97 | 98 | 1 | 14406 MB | 3949 MB |

# binCFI functionality report: ff6069c

| | |
|---|---|
| binCFI | `f6069cb Merge pull request #42 from bincfi/fix/issue-20 (2026-12-30)` |
| variant | `ff6069c` (store `v/ff6069c/store`, loader `~/bce-ff6069c`) |
| scenarios | `bce test ff6069c cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-31T06:56:58+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on ff6069c (2026-12-31T06:56:58+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 51m56s exit 0; total 51m56s finished 2026-12-31T06:56:58+00:00 |

## Verdict

**1 new failure** (failing under ff6069c, passing on the original binaries, not explained in `expected/cover.known`): `squid/connect_mgr`. Each is analysed below.

- Scenario verdicts: PASS 97, DIFF 1
- New: 1; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## New failures

These need a person: a binCFI regression, a gap no one has met before, or a scenario that is flaky in a new way. The likely cause comes from code shape and is a hint, not a diagnosis.

### `squid/connect_mgr`: DIFF

Difference, original vs protected (first 40 lines of `runs/ff6069c/cover/squid/connect_mgr/diff`):

```
--- orig/stdout
+++ prot/stdout
@@ -22,7 +22,7 @@
 GET http://ORIGIN/big 200 TCP_HIT 3146060
 GET http://ORIGIN/big 200 TCP_MISS 3146051
 GET http://ORIGIN/plain.txt 200 TCP_MISS 262
-GET http://bce-proxy:PORT/squid-internal-mgr/info 200 TCP_MISS 2634
+GET http://bce-proxy:PORT/squid-internal-mgr/info 200 TCP_MISS 2635
 GET http://bce-proxy:PORT/squid-internal-mgr/menu 200 TCP_MISS 3814
 GET http://bce-proxy:PORT/squid-internal-mgr/objects 200 TCP_MISS 20359
 squid exit 134
```

Files: `runs/ff6069c/cover/squid/connect_mgr/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover ff6069c squid/connect_mgr`.

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `pyapp/load`. Logs: `runs/ff6069c/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m51s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m59s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m34s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m36s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m23s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m16s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m28s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m49s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m07s |
| cloud | node | 8 | PASS 8 | 20 (0) | 4m29s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m28s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m49s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m50s |
| cloud | squid | 5 | **PASS 4, DIFF 1** | 38 (0) | 2m11s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 21m56s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m50s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m38s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/ff6069c/cover/latest.tsv`; the suite comparison: `runs/ff6069c/cover-cloud.diff`; prewarm log: `runs/ff6069c/cover/cover.log`.
- One scenario: `runs/ff6069c/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-ff6069c/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test ff6069c cover-cloud` re-compares and `./bce func ff6069c --report-only` rewrites this report.
