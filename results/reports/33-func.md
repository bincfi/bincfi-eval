# Baseline functionality (the light, heavy and paper groups, and the catalog repros): binCFI [#33](https://github.com/bincfi/binCFI/pull/33) Docs: the website (bincfi.dev), built with MkDocs

- merge commit: [`d5d3b9d`](https://github.com/bincfi/binCFI/commit/d5d3b9d77f32a85112b1cad497aa5ae25af0c79d) (merged 2026-12-28T19:05:54Z)
- verdict: **PASS**, 228 of 257 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/52580225640 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| light | PASS (known failures only) | 206 | 213 | 0 | 14643 MB | 5818 MB |
| heavy | PASS | 10 | 10 | 0 | 14521 MB | 3740 MB |
| paper | PASS (known failures only) | 12 | 34 | 0 | 14522 MB | 8179 MB |

---

## Group light

## binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-light`: 213 scenarios of 27 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T18:58:45+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-light on fd5d3b9 (2026-12-29T18:58:45+00:00); baseline: baseline/cover-light.fails; known: expected/cover-light.known |
| wall time | cover 60m37s exit 0; total 60m37s finished 2026-12-29T18:58:45+00:00 |

### Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 206, JIT 3, VIOLATION 4
- New: 0; flaky (new, but passed when re-run alone): 0; known: 7; known but now passing (fixed?): 0; failing only on the original: 0
- Known failures by cause: other 4, JIT 3

### Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light | apt | 4 | PASS 4 | 24 (0) | 2m02s |
| light | archive | 6 | PASS 6 | 9 (0) | 0m20s |
| light | bash | 8 | PASS 8 | 12 (0) | 0m23s |
| light | binutils | 6 | PASS 6 | 31 (6) | 21m59s |
| light | curl | 17 | PASS 17 | 41 (8) | 0m50s |
| light | diffutils | 4 | PASS 4 | 2 (0) | 0m05s |
| light | file | 3 | PASS 3 | 6 (0) | 0m05s |
| light | gawk | 8 | PASS 8 | 19 (10) | 0m07s |
| light | gdb | 5 | **PASS 1, VIOLATION 4** | 54 (3) | 1m16s |
| light | git | 20 | **PASS 19, JIT 1** | 34 (0) | 0m51s |
| light | grep | 4 | **PASS 3, JIT 1** | 3 (0) | 0m06s |
| light | groff | 5 | PASS 5 | 14 (1) | 0m12s |
| light | iconv | 3 | PASS 3 | 44 (36) | 0m04s |
| light | icu | 4 | PASS 4 | 10 (0) | 0m25s |
| light | lynx | 22 | PASS 22 | 19 (2) | 1m14s |
| light | make | 4 | PASS 4 | 6 (3) | 0m12s |
| light | openssl | 11 | PASS 11 | 5 (1) | 1m34s |
| light | perl | 10 | PASS 10 | 37 (31) | 0m46s |
| light | poppler | 5 | PASS 5 | 71 (2) | 0m56s |
| light | python3 | 10 | **PASS 9, JIT 1** | 47 (21) | 23m23s |
| light | rsync | 4 | PASS 4 | 9 (0) | 0m12s |
| light | sed | 5 | PASS 5 | 5 (0) | 0m04s |
| light | sgdisk | 3 | PASS 3 | 7 (0) | 0m42s |
| light | sqlite3 | 9 | PASS 9 | 35 (5) | 0m51s |
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m59s |
| light | vim | 12 | PASS 12 | 26 (11) | 0m42s |
| light | wget | 12 | PASS 12 | 10 (0) | 0m17s |

### Known failures

Failing as already explained in `expected/cover.known`. A triage that points at a different case than the explanation is flagged: the known failure may now hide a new one.

- `gdb/breakpoints_bt`, `gdb/python_api`, `gdb/threads_core`, `gdb/watch_catch_signals`: VIOLATION (correct, in a throwaway child): gdb's first run forks a child that executes `push <non-executable page>; ret` on purpose (linux_ptrace_test_ret_to_nx, gdb/nat/linux-ptrace.c); the shadow stack stops it as CET would; gdb prints one warning ("WSTOPSIG 6 is neither SIGTRAP nor SIGSEGV", filtered by cover/gdb.sh) and works on
- `git/grep`: JIT (documented): `git grep -P` loads PCRE2, whose JIT deny mode refuses unless `bincfi jit enable` (ad43f12+; m5d has no opt-in); PCRE2 falls back to its interpreter, output identical (docs/usage.md section 5)
- `grep/pcre_jit`: JIT (documented): same as git/grep, for `grep -P`
- `python3/perf_trampoline`: JIT (documented): `python3 -X perf` needs `bincfi jit enable /usr/bin/python3.12` (ad43f12's prewarm prints this note; m5d predates JIT support); without it Python stops at start-up: "Fatal Python error: init_interp_main: can't initialize the perf trampoline"

### Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/usr/bin/basename` (first needed by `git/merge_strategies`)
- `/usr/bin/envsubst` (first needed by `git/merge_strategies`)
- `/usr/bin/gettext` (first needed by `git/merge_strategies`)
- `/usr/bin/uname` (first needed by `git/merge_strategies`)
- `/usr/bin/wc` (first needed by `git/submodule`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/dbus-send` (first needed by `sqlite3/modes_io`)
- `/usr/bin/less` (first needed by `sqlite3/modes_io`)
- `/usr/bin/perl` (first needed by `sqlite3/modes_io`)
- `/usr/lib/x86_64-linux-gnu/perl/5.38/auto/Encode/Encode.so` (first needed by `sqlite3/modes_io`)
- `/usr/lib/x86_64-linux-gnu/perl-base/auto/Fcntl/Fcntl.so` (first needed by `sqlite3/modes_io`)
- `/usr/lib/x86_64-linux-gnu/perl/5.38/auto/Storable/Storable.so` (first needed by `sqlite3/modes_io`)
- `/usr/lib/x86_64-linux-gnu/perl/5.38/auto/I18N/Langinfo/Langinfo.so` (first needed by `sqlite3/modes_io`)
- `/usr/lib/x86_64-linux-gnu/perl-base/auto/Cwd/Cwd.so` (first needed by `sqlite3/modes_io`)
- `/usr/bin/sleep` (first needed by `sqlite3/wal_two_procs`)
- `/usr/bin/stat` (first needed by `bash/coproc_jobs_traps`)
- `/usr/bin/timeout` (first needed by `bash/coproc_jobs_traps`)
- `/usr/bin/touch` (first needed by `bash/coproc_jobs_traps`)
- `/usr/bin/paste` (first needed by `bash/expansions`)
- `/usr/bin/diff` (first needed by `bash/pipelines_children`)
- `/usr/bin/zstd` (first needed by `archive/tar_compressors`)
- `/usr/bin/ischroot` (first needed by `apt/simulate_solver`)
- `./bce.so` (first needed by `make/load_plugin`)

### Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-light.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-light` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.

---

## Group heavy

## binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-heavy`: 10 scenarios of 2 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T19:52:47+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-heavy on fd5d3b9 (2026-12-29T19:40:35+00:00); baseline: baseline/cover-heavy.fails; known: expected/cover-heavy.known |
| wall time | cover 37m30s exit 0; repro 12m12s exit 0; total 49m42s finished 2026-12-29T19:52:47+00:00 |

### Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 10
- New: 0; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 1; failing only on the original: 0

### Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| heavy | gcc | 5 | PASS 5 | 19 (1) | 33m47s |
| heavy | tshark | 5 | PASS 5 | 66 (13) | 3m43s |

### Known failures that now pass (fixed?)

Explained failures that did not fail this time: fixed by this binCFI version, or the run did not reach them. If fixed, remove the line from `expected/cover.known`.

- `tshark/twopass_lua_prefs` (PASS): FIXED in m14 (6843f33, LDR-29: notes go to syslog when fd 2 is not a terminal); GAP on m5d and ad43f12: before executing /usr/bin/dumpcap (file capabilities) binCFI writes "exec not followed ... (set-id or capabilities)" to the child's stderr, which in Wireshark 4.2 is dumpcap's sync pipe to tshark;

### Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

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

### Failure catalog repros

PRESENT: the catalog failure still reproduces. NOT-SEEN: its signature is absent (fixed, or the repro broke: read `runs/fd5d3b9/repro/<id>.txt`).

```
C09  NOT-SEEN Go binary: disassembly gap (code left without a translation; crypto/* marker) -> false CFI violation  (0m08s)
C15  NOT-SEEN numpy core module (AVX-512 FP16) undecodable -> store miss -> import kills python  (0m35s)
C16  PRESENT  LD_PRELOAD agent not in store -> process killed  (9m47s)
C17  NOT-SEEN thread creation fails under ulimit -v with ulimit -s unlimited  (0m03s)
C18  NOT-SEEN false shadow-stack violation when a signal handler runs on a sigaltstack ranked above the stack  (1m03s)
C19  NOT-SEEN CPython perf trampoline (-X perf) cannot get executable memory  (0m00s)
C21  PRESENT  program named without a directory (NAME or ./NAME) -> --prewarm silently skips its dependencies -> copy exits 127  (0m01s)
C23  NOT-SEEN prewarm given a binCFI copy rewrites it again and files it under the original's build-id (some copies refused with a misleading error)  (0m22s)
C24  PRESENT  jump table whose base is kept in a caller-saved register across a call that preserves it (GCC -fipa-ra) -> not recognized -> false CFI violation (libXi: gedit aborts at start-up)  (0m05s)
C25  PRESENT  retpolines (clang -mretpoline, the default of a clang-built OpenSSH; GCC -mindirect-branch=thunk) -> the thunk rewrites its return address -> false shadow-stack violation at the first indirect call  (0m08s)
```

### Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-heavy.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-heavy` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.

---

## Group paper

## binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-paper`: 34 scenarios of 8 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T19:47:54+00:00 |
| machine | AMD EPYC 9V74 80-Core Processor; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-paper on fd5d3b9 (2026-12-29T19:47:46+00:00); baseline: baseline/cover-paper.fails; known: expected/cover-paper.known |
| wall time | cover 105m07s exit 0; total 105m07s finished 2026-12-29T19:47:46+00:00 |

### Verdict

**No new failures.** Every scenario either passes, or fails for a reason already explained in `expected/cover.known`.

- Scenario verdicts: PASS 12, JIT 11, VIOLATION 11
- New: 0; flaky (new, but passed when re-run alone): 0; known: 22; known but now passing (fixed?): 0; failing only on the original: 0
- Known failures by cause: JIT 11, C24 7, C25 4

### Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| paper | evince | 4 | **PASS 1, VIOLATION 3** | 163 (8) | 8m17s |
| paper | gedit | 4 | **VIOLATION 4** | 142 (15) | 36m06s |
| paper | gimp | 4 | **JIT 4** | 277 (103) | 4m44s |
| paper | lyx | 5 | PASS 5 | 174 (27) | 32m11s |
| paper | mplayer | 6 | PASS 6 | 292 (1) | 6m54s |
| paper | okular | 3 | **JIT 3** | 217 (24) | 6m52s |
| paper | sshclang | 4 | **VIOLATION 4** | 0 (0) | 0m27s |
| paper | wireshark | 4 | **JIT 4** | 175 (34) | 9m35s |

### Known failures

Failing as already explained in `expected/cover.known`. A triage that points at a different case than the explanation is flagged: the known failure may now hide a new one.

- `evince/open_large`, `evince/print_all`, `evince/sidebar_presentation`, `gedit/open_edit_save`, `gedit/print`, `gedit/replace_highlight`, `gedit/spell`: GAP C24 (m14, 2026-12-25): libXi 1.8.1 0x6504, a jump table whose base GCC keeps in caller-saved %r9 across a call to a function that does not touch it (-fipa-ra), is not recognized (the walk assumes every call clobbers %r9); GTK 3 runs it at start-up on X11: CFI violation: ijmp at ..504 to ..570, SIGABRT before the window shows. The documented remedy (override/--relax) does not help (repros/C24)
- `gimp/batch_gui_binary`, `gimp/batch_one_thread`, `gimp/batch_ops`, `gimp/gui_select_filters`: JIT (documented, PCRE2): GLib's GRegex (g_regex_match, from GIMP's procedure database queries) asks PCRE2 for JIT code (pcre2_jit_compile_8); deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable on gimp-2.10 and gimp-console-2.10)
- `okular/open20_scroll_zoom`, `okular/print`, `okular/single_large`: JIT (documented, PCRE2): Qt 5's QMimeDatabase uses QRegularExpression, which asks PCRE2 for JIT code (pcre2_jit_compile_16); deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable /usr/bin/okular)
- `sshclang/copy_large`, `sshclang/keygen`, `sshclang/login`, `sshclang/sftp`: GAP C25 (m14 and snap, 2026-12-25): OpenSSH's configure builds with -mretpoline under clang; the retpoline thunk (__llvm_retpoline_r11: mov %r11,(%rsp); ret) is taken for a changed return address: CFI violation: ret (shadow stack) at the first indirect call (repros/C25)
- `wireshark/live_capture`, `wireshark/open_filter_follow`, `wireshark/save_as`, `wireshark/statistics`: JIT (documented, PCRE2): Qt 6's QRegularExpression (libQt6Core 6.4) asks PCRE2 for JIT code; deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable /usr/bin/wireshark)

### Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/usr/bin/dirname` (first needed by `okular/print`)
- `/usr/bin/awk` (first needed by `lyx/first_run_configure`)
- `/usr/bin/basename` (first needed by `lyx/first_run_configure`)
- `/usr/bin/cat` (first needed by `lyx/first_run_configure`)
- `/usr/bin/chmod` (first needed by `lyx/first_run_configure`)
- `/usr/bin/cmp` (first needed by `lyx/first_run_configure`)
- `/usr/bin/grep` (first needed by `lyx/first_run_configure`)
- `/usr/bin/kpseaccess` (first needed by `lyx/first_run_configure`)
- `/usr/bin/kpsestat` (first needed by `lyx/first_run_configure`)
- `/usr/bin/mf-nowin` (first needed by `lyx/first_run_configure`)
- `/usr/bin/mkdir` (first needed by `lyx/first_run_configure`)
- `/usr/bin/rm` (first needed by `lyx/first_run_configure`)
- `/usr/bin/sed` (first needed by `lyx/first_run_configure`)
- `/usr/bin/sort` (first needed by `lyx/first_run_configure`)
- `/usr/bin/uname` (first needed by `lyx/first_run_configure`)
- `/usr/bin/env` (first needed by `lyx/gui_edit_convert`)
- `/usr/bin/gftopk` (first needed by `lyx/gui_edit_convert`)
- `/usr/bin/mv` (first needed by `lyx/gui_edit_convert`)
- `/usr/bin/gzip` (first needed by `lyx/userguide_formats`)
- `/usr/bin/pdftops` (first needed by `lyx/userguide_formats`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/androiddump` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/ciscodump` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/dpauxmon` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/randpktdump` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sdjournal` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sshdump` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/udpdump` (first needed by `wireshark/live_capture`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/wifidump` (first needed by `wireshark/live_capture`)

### Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-paper.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-paper` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.
