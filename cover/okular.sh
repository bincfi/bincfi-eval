# SPDX-License-Identifier: BSD-2-Clause
# cover/okular.sh -- okular 23.08 (KDE Frameworks 5, Qt 5, its poppler generator plugin), in place of the paper's
# Adobe Reader 9 (Figure 7: "open 20 pdf files; scroll; print; zoom in/out"): Reader 9 for Linux was 32-bit only,
# and binCFI is x86-64 only. These do that experiment in the GUI on a private X display: twenty PDFs opened at
# once in tabs, each visited, scrolled and zoomed, find, printing through Qt's print dialog (okular renders
# PostScript and has Ghostscript's ps2pdf make the PDF: gs runs as a child, protected too), quitting with the
# confirmation of closing many tabs. Qt 5 on X11 loads Mesa's GLX driver (libgallium, libLLVM 20), with OpenGL on
# as deployed (cv_gui; CV_GL=off keeps Mesa out).
CV_PROGS=(/usr/bin/okular)
CV_PREWARM=(/usr/bin/gs /usr/bin/dash /usr/bin/bash)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/qt5/plugins/okular/generators/*.so" /usr/lib/x86_64-linux-gnu/qt5/plugins/okularpart.so
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/imageformats/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/platforms/*.so"
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/platforminputcontexts/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/xcbglintegrations/*.so"
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/kf5/kwindowsystem/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/kf5/kio/*.so"
              "/usr/lib/x86_64-linux-gnu/qt5/plugins/iconengines/*.so" "/usr/lib/x86_64-linux-gnu/qt5/plugins/printsupport/*.so")
CV_TIMEOUT=300
CV_FILTER='s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g; s/[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3,6}/TIME/g'

cv_setup() {   # twenty reports of 1 to 8 chapters (one pdflatex pass each: no table of contents needed)
  local i n; for i in $(seq 1 20); do n=$(printf 'r%02d' $i)
    python3 -I "$CV_ROOT/cover/srv/mkreport.py" $n.tex $(( (i - 1) % 8 + 1 ))
    pdflatex -interaction=nonstopmode $n.tex > /dev/null 2>&1; rm -f $n.aux $n.log $n.out $n.toc $n.lot $n.tex; done
  ls r*.pdf | wc -l
}
ok_start() {   # one window, a tab per file (okularpartrc); the last file's tab is the current one
  mkdir -p "$HOME/.config"; printf '[General]\nShellOpenFileInTabs=true\n' > "$HOME/.config/okularpartrc"
  x okular "$@" & OPID=$!; OW=$(cv_winc okular) || return 1; xdotool windowsize "$OW" 1000 900; sleep 3
  xdotool windowfocus --sync "$OW"; }
ok_quit() {   # quitting with several tabs open asks to confirm
  xdotool windowfocus --sync "$OW"; cv_key ctrl+q
  if [ $# -eq 0 ]; then cv_win '^Confirm Close' > /dev/null && cv_key Return; fi
  cv_exit "$OPID" 30; }

sc_open20_scroll_zoom() {   # twenty files: visit tabs, scroll, zoom in and out, find
  cv_gui || return
  ok_start r*.pdf || return
  step "tab: $(cv_title "$OW")"
  local k; for k in 1 2 3 4 5 6; do cv_key ctrl+Next; step "tab: $(cv_title "$OW")"; cv_key Next Next Next; done
  cv_shot scrolled "$OW"
  cv_key ctrl+plus ctrl+plus; cv_shot zoomin "$OW"
  cv_key ctrl+minus ctrl+minus ctrl+minus; cv_shot zoomout "$OW"
  cv_key ctrl+End; cv_key ctrl+Home; cv_key ctrl+f; cv_type 'Measurements 3'; cv_key Return; sleep 1; cv_key Escape
  cv_shot found "$OW"
  for k in $(seq 1 13); do cv_key ctrl+Next; done; step "tab: $(cv_title "$OW")"
  ok_quit
}
sc_print() {   # print two of the reports through Qt's dialog (Print to File (PDF): $HOME/<document>.pdf)
  cv_gui || return
  ok_start r03.pdf r07.pdf || return
  local d; for d in r07 r03; do
    step "print: $(cv_title "$OW")"; cv_key ctrl+p; cv_win '^Print' > /dev/null || return
    cv_key Return; cv_nowin '^Print' 60
    local i s=-1; for i in $(seq 600); do [ -s "$HOME/$d.pdf" ] && [ "$(stat -c %s "$HOME/$d.pdf")" = "$s" ] && break
      s=$(stat -c %s "$HOME/$d.pdf" 2> /dev/null || echo -1); sleep 0.5; done
    mv "$HOME/$d.pdf" "printed-$d.pdf"; xdotool windowfocus --sync "$OW"; cv_key ctrl+Prior; done
  ok_quit
  cv_pdf printed-r07.pdf printed-r03.pdf
}
sc_single_large() {   # one file, no tabs: continuous scrolling through every page, fit width, quit without confirmation
  cv_gui || return
  ok_start r08.pdf || return
  local k; for k in $(seq 1 40); do xdotool key Next; done; sleep 1; cv_shot paged "$OW"
  cv_key ctrl+Home; cv_shot top "$OW"
  ok_quit single
}
