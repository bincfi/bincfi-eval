# binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-heavy`: 10 scenarios of 2 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T13:25:01+00:00 |
| machine | AMD EPYC 9V45 96-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-heavy on fd5d3b9 (2026-12-29T13:14:47+00:00); baseline: baseline/cover-heavy.fails; known: expected/cover-heavy.known |
| wall time | cover 34m18s exit 0; repro 10m14s exit 0; total 44m32s finished 2026-12-29T13:25:01+00:00 |

## Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 10
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 1; failing only on the original: 0

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| heavy | gcc | 5 | PASS 5 | 19 (1) | 31m05s |
| heavy | tshark | 5 | PASS 5 | 83 (30) | 3m12s |

## Known failures that now pass (fixed?)

Explained failures that did not fail this time: fixed by this binCFI version, or the run did not reach them. If fixed, remove the line from `expected/cover.known`.

- `tshark/twopass_lua_prefs` (PASS): FIXED in m14 (6843f33, LDR-29: notes go to syslog when fd 2 is not a terminal); GAP on m5d and ad43f12: before executing /usr/bin/dumpcap (file capabilities) binCFI writes "exec not followed ... (set-id or capabilities)" to the child's stderr, which in Wireshark 4.2 is dumpcap's sync pipe to tshark;

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/usr/bin/dumpcap` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/androiddump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/ciscodump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/dpauxmon` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/randpktdump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sdjournal` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sshdump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/udpdump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/wifidump` (first needed by `tshark/twopass_lua_prefs`)
- `/usr/bin/make` (first needed by `gcc/cxx_modern`)
- `/usr/bin/mv` (first needed by `gcc/cxx_modern`)
- `/usr/bin/touch` (first needed by `gcc/cxx_modern`)

## Failure catalog repros

PRESENT: the catalog failure still reproduces. NOT-SEEN: its signature is absent (fixed, or the repro broke: read `runs/fd5d3b9/repro/<id>.txt`).

```
C09  NOT-SEEN Go binary: disassembly gap (code left without a translation; crypto/* marker) -> false CFI violation  (0m08s)
C15  NOT-SEEN numpy core module (AVX-512 FP16) undecodable -> store miss -> import kills python  (0m27s)
C16  PRESENT  LD_PRELOAD agent not in store -> process killed  (7m56s)
C17  NOT-SEEN thread creation fails under ulimit -v with ulimit -s unlimited  (0m02s)
C18  NOT-SEEN false shadow-stack violation when a signal handler runs on a sigaltstack ranked above the stack  (1m10s)
C19  NOT-SEEN CPython perf trampoline (-X perf) cannot get executable memory  (0m00s)
C21  PRESENT  program named without a directory (NAME or ./NAME) -> --prewarm silently skips its dependencies -> copy exits 127  (0m00s)
C23  NOT-SEEN prewarm given a binCFI copy rewrites it again and files it under the original's build-id (some copies refused with a misleading error)  (0m20s)
C24  PRESENT  jump table whose base is kept in a caller-saved register across a call that preserves it (GCC -fipa-ra) -> not recognized -> false CFI violation (libXi: gedit aborts at start-up)  (0m05s)
C25  PRESENT  retpolines (clang -mretpoline, the default of a clang-built OpenSSH; GCC -mindirect-branch=thunk) -> the thunk rewrites its return address -> false shadow-stack violation at the first indirect call  (0m06s)
```

## Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-heavy.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-heavy` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.
