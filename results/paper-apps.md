# The Bin-CFI paper's programs under binCFI m14 (2026-12-25)

Variant **m14** (6843f33, main after PR #14), deny mode, Ubuntu 24.04 on WSL2 (20 cores, 15.8 GB RAM plus 32 GB
swap). Each program runs as a whole process: the program, its libraries, its `dlopen` modules and the programs it
starts, all from m14's store. Every scenario runs once as the original and once protected, in identical scratch
directories, and the two runs are compared: exit codes, output and files, and screenshots for the desktop programs.
Desktop programs run on a private Xvfb display with OpenGL on, as deployed. Re-run with `./bce cover m14 paper`, or
as a suite: `./bce test m14 cover-paper` (RUNBOOK.md §4 and §11).

The whole functionality set now runs as a `bce test` suite (`cover`, in `all` and so in `bce full`): 257 scenarios
of 37 programs. Originals: 257 PASS in 20 min (the baseline). m14: 227 PASS, 14 JIT (PCRE2, documented), 15
VIOLATION (gdb's 4, which are correct; C24 7; C25 4), 1 DIFF that was a race in the openssl scenario (fixed, then
PASS), in 46 min including the first prewarm of the light and heavy apps. tshark's `twopass_lua_prefs`, a gap on
m5d, passes on m14 (PR #14's syslog change).

## Summary

| Paper program and experiment | Covered by | Scenarios | Original vs original | m14 |
|---|---|---|---|---|
| perl, vim, lynx, ssh/scp (GCC), binutils | the light group (`cover/perl.sh`, `vim.sh`, `lynx.sh`, `ssh.sh`, `binutils.sh`) | 59 | PASS | 58 PASS, 1 JIT (`git grep -P`: PCRE2, documented) |
| coreutils | binCFI's `scripts/coreutils_check.py` (`make check`) | | | not run here |
| gedit: open several files, edit, print, save | `cover/gedit.sh` | 4 | 4 PASS | **4 VIOLATION** (C24, new) |
| evince: open a large PDF | `cover/evince.sh` (161-page report: search, sidebar, presentation, print, thumbnailer) | 4 | 4 PASS | **3 VIOLATION** (C24), 1 PASS (thumbnailer) |
| acroread 9: open 20 PDFs, scroll, zoom, print | `cover/okular.sh` (Reader 9 is 32-bit only) | 3 | 3 PASS | 3 JIT: PCRE2 refused, fell back, **same behaviour** |
| gimp: load a JPEG, crop, blur, sharpen | `cover/gimp.sh` (batch and GUI, 6 formats out and back) | 4 | 4 PASS | 4 JIT: PCRE2 refused, fell back, **same behaviour** (1 of 10 runs of one scenario differed, see 7) |
| lyx: open a large report, edit, convert to PDF, DVI, PS | `cover/lyx.sh` | 5 | 5 PASS | **5 PASS** (one after a scenario fix, see 8) |
| mplayer: play an MP3 | `cover/mplayer.sh` (also WAV, filters, video frames, X11 output) | 6 | 6 PASS | **6 PASS** |
| Wireshark: capture on a LAN for 20 minutes | `cover/wireshark.sh` (open, filter, follow, statistics, save, live capture) | 4 | 4 PASS | 4 JIT: PCRE2 refused, fell back, **same behaviour** (live capture: 60 s) |
| clang-compiled ssh and scp: log in, copy a large file | `cover/sshclang.sh` (OpenSSH 9.6p1, clang 18) | 4 | 4 PASS | **4 VIOLATION** (C25, new) |
| firefox | excluded | | | |
| SPEC CPU2006 | no media | | | |

"Same behaviour" for JIT means the outputs, files and screenshots matched the original's: the program worked,
with PCRE2's interpreter instead of its JIT. Counting those, 5 of the 8 paper programs work under m14 (okular, GIMP,
LyX, mplayer, Wireshark), and 3 stop at a false CFI violation before doing anything (gedit, evince's viewer, the
clang-built ssh/scp).

## 1. GTK 3 programs stop at start-up: a jump table the analysis misses (C24, new)

gedit and evince abort before their window shows: `binCFI: CFI violation: ijmp at …504 to …570`, SIGABRT.

- **Where:** libXi 1.8.1 (`libXi.so.6.1.0`, build-id 814ac676…) at 0x6504, found from `/proc/PID/maps` under gdb.
  The dispatch is `cmpw $0x9,(%rdi); ja; movzwl (%rdi),%eax; movslq (%r9,%rax,4),%rax; add %r9,%rax;
  notrack jmp *%rax`, with `lea table(%rip),%r9` at 0x64b8 and `call 0x38a0` at 0x64eb in between. The table at 0x10230 has 10 entries;
  0x6570 is case 1. `bincfi sites` shows the site as `ijmp  CALL, then RET  evidence: notrack`, not as a table.
- **Cause:** GCC's interprocedural register allocation (`-fipa-ra`, on at -O2) keeps the table base in
  caller-saved %r9 across the call, because the callee (0x38a0) never writes %r9. binCFI's jump-table walk treats
  every call as clobbering all caller-saved registers, so it loses the base (it does find the bound, 10). Built
  with `-fno-ipa-ra`, the same source puts the base in %r13 and is recognized: `repros/C24-jump-table-ipa-ra/jt.c`
  (30 lines) shows both. Not computed code pointers: a plain switch whose table binCFI fails to identify.
  (Corrected: a first version blamed the memory-operand bound and the loop.)
- **No workaround:** the documented remedy (usage.md §7: `bincfi override add LIB SITE`, `rewrite --relax`) lets
  the site accept either target class (CALL or RET). Case labels are neither, so the relaxed copy stops the same way.
- **Breadth:** across the 649 modules of m14's store, 2903 `notrack` indirect jumps are left as plain `ijmp`
  (GCC marks its switch dispatches `notrack` under `-fcf-protection`): libLLVM 20 2087, libLLVM 18 801, libgallium
  8, libwayland-client 2, and one each in libc (`__res_context_query`), libpng16, libpango, libseccomp and libXi.
  Four of the six outside libLLVM/libgallium keep the base in a caller-saved register (libpango, libwayland-client
  twice, libpng16), so are likely the same cause; libseccomp's base is in callee-saved %r14 and libc's is a
  one-entry table read at a fixed address. Each is a false violation only if it runs.
- **Likelihood:** high for desktop Linux: both GTK 3 programs tested stop before their window shows. GIMP 2.10
  (GTK 2) ran its GUI scenario without reaching the site; the Qt programs do not use libXi.

## 2. The paper's clang-compiled ssh and scp stop at the first indirect call: retpolines (C25, new)

Every protected run of the clang-built `ssh`, `scp`, `sftp` and `ssh-keygen` aborts:
`binCFI: CFI violation: ret (return address changed; shadow stack)`.

- **Cause:** OpenSSH's configure adds `-mretpoline` when the compiler takes it (clang does; it is one of its
  hardening flags), so each indirect call goes through `__llvm_retpoline_r11`: `call 1f; pause; lfence; jmp;
  1: mov %r11,(%rsp); ret`. The thunk replaces its own return address with the target and returns to it. A shadow
  stack, binCFI's or CET's, takes that for a changed return address. `ssh-keygen` has 40 calls through the thunk,
  `ssh` 71.
- **Not only clang:** GCC's `-mindirect-branch=thunk` (`__x86_indirect_thunk_rax`) stops the same way. On snap
  (4c74ccc) the GCC case and the clang-built OpenSSH fail too; only the 10-line clang case passes there.
  `repros/C25-retpoline-thunks/` has both.
- **Likelihood:** certain for OpenSSH built with clang from upstream's configure; low elsewhere. Distributions'
  GCC builds rarely use user-space retpolines (Ubuntu's own ssh passes in the light group), and GCC refuses
  `-mindirect-branch=thunk` together with `-fcf-protection` because CET has the same conflict.
- **Fix direction:** recognize the two thunk shapes structurally and check each call to a thunk as `call *REG`.

## 3. PCRE2's JIT in Qt and GLib (documented, programs work)

okular, GIMP and Wireshark each ask PCRE2 for JIT code at start-up, in every scenario. Deny mode refuses
("denied: executable memory outside any module"), PCRE2 falls back to its interpreter, and the program does the same
thing. From `strace -k` of the originals:

| Program | Through | PCRE2 |
|---|---|---|
| okular | Qt 5.15 `QMimeDatabase` → `QRegularExpression` | `pcre2_jit_compile_16` |
| Wireshark 4.2 | Qt 6.4 `QRegularExpression` | `pcre2_jit_compile_16` |
| GIMP 2.10 | GLib's `g_regex_match`, from procedure-database queries | `pcre2_jit_compile_8` |

So every Qt 5 and Qt 6 program and every GLib program that uses `GRegex` meets this. It is the documented PCRE2
case (the same as `git grep -P` in the light group); m14 has the per-program opt-in, `bincfi jit enable PROGRAM`.

## 4. libLLVM 20 can be rewritten, given about 18 GB of memory and swap

Mesa 25.2's `libgallium` links libLLVM 20, and GTK 3 and Qt 5 load Mesa's GLX driver at start-up on X11. Without
swap the rewrite was killed by the OOM killer (13.9 GB resident, 2026-12-25 morning). With the 32 GB swap file:

| | |
|---|---|
| libLLVM.so.20.1 (143 MB) | rewritten in 889 s |
| libLLVM.so.18.1 (discovery: binutils' LLVMgold plugin) | 580 s |
| the whole prewarm | 272 modules, 25 min wall, 22 min CPU |
| peak | 13.6 GB resident in one rewrite process (`/usr/bin/time`); at the deepest swap, 9.9 GB resident plus 8.1 GB swapped: about 18 GB in all |

The rewritten libLLVM 20 and libgallium load in gedit, evince, okular and LyX (the LD_DEBUG census). LyX passes
with them, and okular's only difference is the PCRE2 JIT, so Mesa's GLX set-up runs through the rewritten copies.
No scenario renders with OpenGL, so llvmpipe never compiles shader code; that path is untested. The scenarios now
run with OpenGL on by default (`CV_GL=off` keeps Mesa out, for a machine that cannot rewrite libLLVM).

## 5. Programs that prewarming did not predict

The harness prewarms a module when a run reveals it missing and records it (`runs/m14/cover/auto-prewarm.tsv`).
For the paper group, only LyX needed that: nine programs that LyX's `configure.py` and TeX's font generation start
through shell scripts (`cat`, `cmp`, `grep`, `sed`, `kpseaccess`, `kpsestat`, `mf-nowin`, `gftopk`, `pdftops`).
This is the gap binCFI's PROGRESS.md already lists for discovery ("commands a shell script runs"). In deny mode
each would have stopped the export.

## 6. Wireshark's live capture

The paper captured on a LAN for 20 minutes. Here `wireshark/live_capture` captures on `any` for 60 seconds
(`CV_WS_SECONDS`), with Wireshark protected and running as the user with group `wireshark` for that process only,
while the harness sends 9 marked HTTP requests. Under m14 the capture, the live display and the saved file matched
the original: every marked request captured, the same protocol stack (`sll:ethertype:ip:tcp:http`). The verdict is
JIT only because of the PCRE2 fallback (3). dumpcap is never protected: it has file capabilities, so binCFI does not
follow the exec. A 20-minute run was started and stopped at the user's word: 60 s is enough.

## 7. An intermittent difference in GIMP on one thread

`gimp/batch_one_thread` (GEGL with `num-processors 1`) once wrote different pixels in all six export formats. That
was 1 of 10 protected runs; the original gave 0 differences in 16 runs. The other 9 protected runs matched exactly.
Not explained. The PCRE2 fallback is in procedure lookup, not image code. The protected run is about 6 times
slower, so a timing-dependent path in GEGL or babl is the likelier cause. In the `cover` suite such a scenario is
re-run alone once and shows as FLAKY.

## 8. What the original-vs-original check caught in the scenarios

Before any protected run, each scenario ran twice as the original. These were scenario bugs, all fixed:

- mplayer: the `eq2` filter makes mplayer 1.5 write no video frames; replaced by `mirror`.
- sshclang: the sftp batch used a wrong relative path, so nothing was uploaded.
- GIMP GUI: the first window of class `gimp` is the splash screen, which goes away, so the mouse selection
  missed the canvas (`gimp-selection-bounds` returned no selection). Now the scenario waits for the image window.
  The selection outline is animated, so the screenshot after the undo hides it.
- Wireshark live capture: the capture timer starts when Wireshark launches, before its window shows, so the last
  test request could fall after the capture ended. Requests are now timed from the launch.
- Qt programs (okular, LyX, Wireshark): the text cursor blinked into screenshots. Qt's own KDE theme with
  `CursorBlinkRate=0` stops it. LyX's status line changes a moment after an export; a cursor move sets it first.
- LyX: ImageMagick's and LyX's temporary names are random (filtered), and the exported image copies get mode 600
  or 644 at random (normalized).
- Two manifest globs matched nothing on this machine (okular's Qt `styles`, GIMP's GTK 2 `engines`), and a glob
  that matches nothing stops the whole `bincfi prewarm`. The harness now leaves such a glob out, with a note.
- The harness's syslog listener (`lib/syslogd.py`) could spin forever when SIGTERM arrived while it was blocked
  (`settimeout` in a signal handler makes CPython retry the interrupted `recv` on a non-blocking socket).

## 9. Notes

- **okular stands in for Adobe Reader 9**, which exists only for 32-bit x86, and binCFI is 64-bit only.
  The scenarios are the paper's: 20 PDFs in tabs, scrolling, zoom, printing.
- **Desktop settings for repeatable screens:** no window manager, so each window is found by title and given the
  keyboard; GTK animations and cursor blinking off; GSettings in memory; a private D-Bus session bus.
- **Not covered:** the GL rendering path (no scenario draws with OpenGL), and Wayland (the scenarios use X11).
