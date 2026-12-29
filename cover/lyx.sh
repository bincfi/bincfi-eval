# SPDX-License-Identifier: BSD-2-Clause
# cover/lyx.sh -- LyX 2.4.0 (Qt 5) and tex2lyx. Bin-CFI's paper (Figure 7) ran lyx 2.0.0: "open a large report;
# edit; convert to pdf/dvi/ps". The report is 161 pages (cover/srv/mkreport.py: chapters, maths, tables, lists,
# footnotes, a picture, references, a bibliography), imported by the protected tex2lyx. LyX converts by running
# programs (pdflatex, latex, dvips, python3 for its scripts), which binCFI follows: the TeX engines run protected
# too. Batch exports to PDF, DVI and PostScript (pdfTeX honours SOURCE_DATE_EPOCH: byte-exact); LyX's own manual
# (UserGuide.lyx, about 150 pages) exported to LaTeX, XHTML and plain text (it needs packages from texlive-latex-
# extra, not installed, to typeset); LyX's first run, which configures itself with configure.py (python3, latex);
# and the GUI on a private X display: open the report, type, insert maths, save, convert to PDF, DVI and PS
# through LyX's command buffer, quit.
CV_PROGS=(/usr/bin/lyx /usr/bin/tex2lyx)
CV_PREWARM=(/usr/bin/python3.12 /usr/bin/pdftex /usr/bin/dvips /usr/bin/kpsewhich /usr/bin/dash /usr/bin/bash /usr/bin/convert-im6.q16
            /usr/bin/gs /usr/bin/which)
CV_MANIFESTS=(python3 "/usr/lib/x86_64-linux-gnu/qt5/plugins/platforms/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/imageformats/*.so"
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/platforminputcontexts/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/xcbglintegrations/*.so"
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/iconengines/*.so" "/usr/lib/x86_64-linux-gnu/ImageMagick-6.9.12/modules-Q16/coders/*.so")
CV_TIMEOUT=600
# LyX names its temporary directory at random (/tmp/lyx_tmpdir.XXXX) and reports its run times; ImageMagick's
# temporary files (magick-<random>) and LyX's preview files (lyxpreview<random>) are named at random too. The
# icons in the manuals are SVG, and ImageMagick's SVG delegate (rsvg-convert, package librsvg2-bin) is not installed
# here: both runs report the same failed conversions and the export goes on without those images
CV_FILTER='s#lyx_tmpdir\.[A-Za-z0-9]+#lyx_tmpdir.X#g; s#lyx_tmpbuf[0-9]+#lyx_tmpbufN#g; s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g; s#magick-[A-Za-z0-9_-]{32}#magick-X#g; s#lyxpreview[A-Za-z0-9_]{6}#lyxpreviewX#g'

cv_setup() {
  python3 -I "$CV_ROOT/cover/srv/mkreport.py" report.tex 24
  cp /usr/share/lyx/doc/UserGuide.lyx /usr/share/lyx/doc/Tutorial.lyx .
  # a configured user directory, made once by the original LyX (its first run configures ~/.lyx), for the
  # scenarios that do not test the first run
  QT_QPA_PLATFORM=offscreen lyx -batch -e text Tutorial.lyx > /dev/null 2>&1; rm -f Tutorial.txt
  cp -a "$HOME/.lyx" userdir; [ -f userdir/lyxrc.defaults ] && echo "userdir configured"
}
lyx_env() { export FORCE_SOURCE_DATE=1; mkdir -p "$HOME"; rm -rf "$HOME/.lyx"; cp -a userdir "$HOME/.lyx"; }
LB() { x lyx -batch "$@" 2> lyx.err; local rc=$?; grep -v -E '^(support/Systemcall|This is pdfTeX| restricted|entering extended|LaTeX2e|L3 programming)' lyx.err | head -20; rm -f lyx.err; return $rc; }

sc_report_pdf_dvi_ps() {   # tex2lyx imports the report; LyX converts it to PDF (pdflatex), DVI (latex) and PostScript (dvips)
  lyx_env; export QT_QPA_PLATFORM=offscreen
  x tex2lyx report.tex 2>&1; grep -c '^\\begin_layout Chapter' report.lyx
  local f; for f in pdf2 dvi ps; do LB -e $f report.lyx; echo "export $f: rc $?"; done
  ls -l report.pdf report.dvi report.ps | awk '{print $5, $NF}'; pdfinfo report.pdf | grep -E '^Pages:'
}
sc_userguide_formats() {   # LyX's own manual to LaTeX, XHTML and plain text (no TeX run)
  lyx_env; export QT_QPA_PLATFORM=offscreen
  local f; for f in latex xhtml text; do LB -e $f UserGuide.lyx; echo "export $f: rc $?"; done
  ls UserGuide.* | sort; wc -l UserGuide.tex UserGuide.xhtml UserGuide.txt 2> /dev/null
  # the exports copy the manual's images next to it (e_<hash>_<name>), some with mode 600 and some 644, varying
  # from run to run in the original too: contents compared, modes made equal
  find . -maxdepth 1 -name 'e_*' -type f -exec chmod 644 {} +
}
sc_tutorial_pdf() {   # the tutorial typeset (one figure is SVG and needs inkscape, not installed: LyX reports it and goes on)
  lyx_env; export QT_QPA_PLATFORM=offscreen
  LB -e pdf2 Tutorial.lyx; echo "export pdf2: rc $?"; pdfinfo Tutorial.pdf | grep -E '^Pages:'
}
sc_first_run_configure() {   # a user without ~/.lyx: LyX runs configure.py (python3, which, latex on chkconfig.ltx)
  export FORCE_SOURCE_DATE=1 QT_QPA_PLATFORM=offscreen
  LB -e text Tutorial.lyx; echo "rc $?"; wc -l < Tutorial.txt
  [ -f "$HOME/.lyx/lyxrc.defaults" ] && grep -c '^\\converter' "$HOME/.lyx/lyxrc.defaults"
  sed -n '/^\\Format/p' "$HOME/.lyx/lyxrc.defaults" | wc -l; ls "$HOME/.lyx" | sort
}
sc_gui_edit_convert() {   # the GUI: open the report, edit, save, convert to PDF, DVI and PS through the command buffer
  cv_gui || return
  lyx_env; x tex2lyx report.tex 2> /dev/null
  x lyx report.lyx 2> lyx.err & local LP=$!
  local W; W=$(cv_winc lyx 90) || return; xdotool windowsize "$W" 1200 950; sleep 4; xdotool windowfocus --sync "$W"
  cv_key ctrl+Home; cv_key Down Down Down; cv_type 'Edited under binCFI. '
  cv_key ctrl+m; cv_type 'x^2+y_1'; cv_key Escape; cv_type ' is a formula.'
  cv_key ctrl+End; cv_type ' The end.'
  cv_key ctrl+s; sleep 2
  local f out; for f in pdf2:report.pdf dvi:report.dvi ps:report.ps; do out=${f#*:}
    cv_key alt+x; sleep 1; cv_type "buffer-export ${f%%:*}"; cv_key Return
    local i s=-1; for i in $(seq 600); do [ -s "$out" ] && [ "$(stat -c %s "$out")" = "$s" ] && break
      s=$(stat -c %s "$out" 2> /dev/null || echo -1); sleep 0.5; done
    echo "$out: $([ -s "$out" ] && echo written || echo missing)"; xdotool windowfocus --sync "$W"; done
  # the status line says "Successful export" a moment after the file is complete: a cursor move then sets it to
  # the font at the cursor, the same in every run
  sleep 2; cv_key Left Right; cv_shot edited "$W"
  cv_key ctrl+q; cv_exit "$LP" 60
  grep -v -E '^(support/Systemcall|This is pdfTeX| restricted|entering extended|LaTeX2e|L3 programming)' lyx.err | head -20; rm -f lyx.err
  grep -c 'Edited under binCFI' report.lyx; pdfinfo report.pdf | grep -E '^Pages:'
}
