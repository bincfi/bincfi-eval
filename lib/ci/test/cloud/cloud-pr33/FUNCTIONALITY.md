# binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T10:19:40+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-cloud on fd5d3b9 (2026-12-29T10:19:40+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 54m21s exit 0; total 54m21s finished 2026-12-29T10:19:40+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 98
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m51s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m54s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m34s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m37s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m25s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 2m20s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m29s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 5m02s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 1m06s |
| cloud | node | 8 | PASS 8 | 20 (0) | 4m26s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m27s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m42s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m52s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 4m20s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 22m42s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m53s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m41s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/lib/x86_64-linux-gnu/perl-base/auto/Cwd/Cwd.so` (first needed by `squid/auth_rewrite`)
- `/usr/lib/x86_64-linux-gnu/perl/5.38/auto/Encode/Encode.so` (first needed by `squid/auth_rewrite`)
- `/usr/lib/x86_64-linux-gnu/perl-base/auto/Fcntl/Fcntl.so` (first needed by `squid/auth_rewrite`)
- `/usr/lib/x86_64-linux-gnu/perl/5.38/auto/Storable/Storable.so` (first needed by `squid/auth_rewrite`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-cloud.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-cloud` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.
