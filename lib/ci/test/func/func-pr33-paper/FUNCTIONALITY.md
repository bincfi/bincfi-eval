# binCFI functionality report: fd5d3b9

| | |
|---|---|
| binCFI | `d5d3b9d Merge pull request #33 from bincfi/docs-index (2026-12-28)` |
| variant | `fd5d3b9` (store `v/fd5d3b9/store`, loader `~/bce-fd5d3b9`) |
| scenarios | `bce test fd5d3b9 cover-paper`: 34 scenarios of 8 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-29T14:47:42+00:00 |
| machine | Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz; 7.0.0-1020-azure; glibc 2.39 |
| compared with | cover-paper on fd5d3b9 (2026-12-29T14:47:35+00:00); baseline: baseline/cover-paper.fails; known: expected/cover-paper.known |
| wall time | cover 125m14s exit 0; total 125m14s finished 2026-12-29T14:47:35+00:00 |

## Verdict

**1 new failure** (failing under fd5d3b9, passing on the original binaries, not explained in `expected/cover.known`): `lyx/gui_edit_convert`. Each is analysed below.

- Scenario verdicts: PASS 11, JIT 10, VIOLATION 11, BROKEN 1, SKIP 1
- New: 1; flaky (new, but passed when re-run alone): 0; known: 21; known but now passing (fixed?): 1; failing only on the original: 0
- Known failures by cause: JIT 10, C24 7, C25 4

## New failures

These need a person: a binCFI regression, a gap no one has met before, or a scenario that is flaky in a new way. The likely cause comes from code shape and is a hint, not a diagnosis.

### `lyx/gui_edit_convert`: JIT

Difference, original vs protected (first 40 lines of `runs/fd5d3b9/cover/lyx/gui_edit_convert/diff`):

```
--- orig/stdout
+++ prot/stdout
@@ -36,7 +36,7 @@
 
 report.dvi: written
 report.ps: written
-screen edited: 48158df5b851beee
+screen edited: ffa9784ea6fc29af
 This is dvips(k) 2023.1 (TeX Live 2023)  Copyright 2023 Radical Eye Software (www.radicaleye.com)
 ' TeX output 2026.01.01:0000' -> report.ps
 
--- orig/files
+++ prot/files
@@ -1,6 +1,6 @@
 99c42ff58c7c89d9fe50d520238ef2c80234bdee4104af12d5c48cbd66ba57c2  ./Tutorial.lyx
 c51b12c08ca5bf6af9e43f250961e752ce613627285a51faa5a428cd4f464738  ./UserGuide.lyx
-10788aef748588341fd720ab2ac0962a43ba4879132ce78e89b45cc566769019  ./edited.png
+bbf9629f8c34ed6330bbddbf58b95f4fa50e5b5d6d0c8abd94f8892d171a3ac8  ./edited.png
 6a1c1c1a6360c9684a285b609d6ccdff473850ae13f8be51e2916f5caadf0aff  ./report.dvi
 3f3962ae0ee697feb5391c0aead88fbed3553fad09a55bd1259312d778ee11b9  ./report.lyx
 134b8e1062050b2a0de5acf5f621d33fa3399d9cd5245db65c2901c88bfa5c70  ./report.lyx~
@@ -36,7 +36,7 @@
 d userdir/ui
 f Tutorial.lyx 644 101463
 f UserGuide.lyx 644 936469
-f edited.png 644 395603
+f edited.png 644 395509
 f report.dvi 644 799800
 f report.lyx 644 546972
 f report.lyx~ 644 542572
```

binCFI's messages:

```
      1 binCFI: note: a JIT engine asks for executable memory in a program not opted in to it: `bincfi jit enable PROGRAM` (docs/usage.md)
      1 binCFI: denied: executable memory outside any module (CFI cannot check code there)
```

Files: `runs/fd5d3b9/cover/lyx/gui_edit_convert/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover fd5d3b9 lyx/gui_edit_convert`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| paper | evince | 4 | **PASS 1, VIOLATION 3** | 163 (8) | 8m12s |
| paper | gedit | 4 | **VIOLATION 4** | 142 (15) | 34m44s |
| paper | gimp | 4 | **JIT 4** | 277 (103) | 4m45s |
| paper | lyx | 5 | **PASS 4, JIT 1** | 174 (27) | 33m38s |
| paper | mplayer | 6 | PASS 6 | 292 (1) | 6m41s |
| paper | okular | 3 | **BROKEN 1, JIT 2** | 217 (24) | 26m34s |
| paper | sshclang | 4 | **VIOLATION 4** | 0 (0) | 0m25s |
| paper | wireshark | 4 | **JIT 3, SKIP 1** | 175 (34) | 6m40s |

## Known failures

Failing as already explained in `expected/cover.known`. A triage that points at a different case than the explanation is flagged: the known failure may now hide a new one.

- `evince/open_large`, `evince/print_all`, `evince/sidebar_presentation`, `gedit/open_edit_save`, `gedit/print`, `gedit/replace_highlight`, `gedit/spell`: GAP C24 (m14, 2026-12-25): libXi 1.8.1 0x6504, a jump table whose base GCC keeps in caller-saved %r9 across a call to a function that does not touch it (-fipa-ra), is not recognized (the walk assumes every call clobbers %r9); GTK 3 runs it at start-up on X11: CFI violation: ijmp at ..504 to ..570, SIGABRT before the window shows. The documented remedy (override/--relax) does not help (repros/C24)
- `gimp/batch_gui_binary`, `gimp/batch_one_thread`, `gimp/batch_ops`, `gimp/gui_select_filters`: JIT (documented, PCRE2): GLib's GRegex (g_regex_match, from GIMP's procedure database queries) asks PCRE2 for JIT code (pcre2_jit_compile_8); deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable on gimp-2.10 and gimp-console-2.10)
- `okular/open20_scroll_zoom`, `okular/print`, `okular/single_large`: JIT (documented, PCRE2): Qt 5's QMimeDatabase uses QRegularExpression, which asks PCRE2 for JIT code (pcre2_jit_compile_16); deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable /usr/bin/okular)
- `sshclang/copy_large`, `sshclang/keygen`, `sshclang/login`, `sshclang/sftp`: GAP C25 (m14 and snap, 2026-12-25): OpenSSH's configure builds with -mretpoline under clang; the retpoline thunk (__llvm_retpoline_r11: mov %r11,(%rsp); ret) is taken for a changed return address: CFI violation: ret (shadow stack) at the first indirect call (repros/C25)
- `wireshark/open_filter_follow`, `wireshark/save_as`, `wireshark/statistics`: JIT (documented, PCRE2): Qt 6's QRegularExpression (libQt6Core 6.4) asks PCRE2 for JIT code; deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable /usr/bin/wireshark)

## Known failures that now pass (fixed?)

Explained failures that did not fail this time: fixed by this binCFI version, or the run did not reach them. If fixed, remove the line from `expected/cover.known`.

- `wireshark/live_capture` (SKIP): JIT (documented, PCRE2): Qt 6's QRegularExpression (libQt6Core 6.4) asks PCRE2 for JIT code; deny mode refuses, PCRE2 falls back to its interpreter, same behaviour (opt-in: bincfi jit enable /usr/bin/wireshark)

## Modules prewarming missed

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
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/androiddump` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/ciscodump` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/dpauxmon` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/randpktdump` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sdjournal` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/sshdump` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/udpdump` (first needed by `wireshark/open_filter_follow`)
- `/usr/lib/x86_64-linux-gnu/wireshark/extcap/wifidump` (first needed by `wireshark/open_filter_follow`)

## Where to look

- Every verdict: `runs/fd5d3b9/cover/latest.tsv`; the suite comparison: `runs/fd5d3b9/cover-paper.diff`; prewarm log: `runs/fd5d3b9/cover/cover.log`.
- One scenario: `runs/fd5d3b9/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fd5d3b9/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fd5d3b9 cover-paper` re-compares and `./bce func fd5d3b9 --report-only` rewrites this report.
