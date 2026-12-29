# SPDX-License-Identifier: BSD-2-Clause
# cover/evince.sh -- evince 46.3 (GTK 3, its PDF backend module on poppler-glib) and evince-thumbnailer. Bin-CFI's
# paper (Figure 7) ran evince 3.2.1: "open a large pdf file". These open a 161-page report (cover/srv/mkreport.py,
# typeset by the original pdflatex) in the GUI on a private X display: paging, jumping to the end and back, going
# to a page by number, find (poppler's text extraction), zoom, the sidebar's thumbnails and outline, presentation
# mode, printing every page to a PDF through GTK's print dialog (poppler renders to cairo); the thumbnailer on
# the report and on poppler's feature PDF (cover/srv/mkpdf.py). Screens are compared once settled.
CV_PROGS=(/usr/bin/evince /usr/bin/evince-thumbnailer)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/evince/4/backends/*.so"
              "/usr/lib/x86_64-linux-gnu/gio/modules/*.so" "/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/*.so"
              "/usr/lib/x86_64-linux-gnu/gtk-3.0/3.0.0/printbackends/*.so")
CV_TIMEOUT=300
CV_FILTER='s/\(([a-z-]+):[0-9]+\)/(\1:PID)/g; s/[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3,6}/TIME/g'

cv_setup() {
  python3 -I "$CV_ROOT/cover/srv/mkreport.py" big.tex 24
  pdflatex -interaction=nonstopmode big.tex > /dev/null 2>&1; pdflatex -interaction=nonstopmode big.tex > /dev/null 2>&1
  rm -f big.aux big.log big.out big.toc big.lot big.tex
  python3 -I "$CV_ROOT/cover/srv/mkpdf.py" features.pdf
  pdfinfo big.pdf | grep -E '^Pages:'
}
ev_start() { x evince "$@" & EPID=$!; EW=$(cv_win "${1##*/}") || return 1; xdotool windowsize "$EW" 900 1000; sleep 2; }
ev_quit() { xdotool windowfocus --sync "$EW"; cv_key ctrl+w; cv_exit "$EPID" 30; }

sc_open_large() {   # page through the report, go to a page, find, zoom
  cv_gui || return
  ev_start big.pdf || return
  cv_shot first "$EW"
  cv_key ctrl+End; cv_shot last "$EW"
  cv_key Page_Up Page_Up Page_Up; cv_shot back3 "$EW"
  cv_key ctrl+Home; cv_key ctrl+l; cv_type '80'; cv_key Return; cv_shot page80 "$EW"
  cv_key ctrl+f; cv_type 'Measurements 13'; cv_key Return; sleep 2; cv_key Escape; cv_shot found "$EW"
  cv_key ctrl+plus ctrl+plus; cv_shot zoomin "$EW"
  cv_key ctrl+minus ctrl+minus ctrl+minus; cv_shot zoomout "$EW"
  ev_quit
}
sc_sidebar_presentation() {   # thumbnails and outline in the sidebar; presentation mode, paging, leaving it
  cv_gui || return
  ev_start big.pdf || return
  cv_key F9; sleep 2; cv_shot sidebar "$EW"
  cv_key F9; cv_key F5; sleep 2; cv_key Next Next Next; cv_shot presentation
  cv_key Escape; sleep 1
  ev_quit
}
sc_print_all() {   # every page of the report to a PDF (GTK's file printer writes $HOME/<document>.pdf)
  cv_gui || return
  ev_start big.pdf || return
  cv_key ctrl+p; cv_win '^Print$' > /dev/null || return
  cv_key Down Return; cv_nowin '^Print$' 120
  local i s=-1; for i in $(seq 600); do [ -s "$HOME/big.pdf" ] && [ "$(stat -c %s "$HOME/big.pdf")" = "$s" ] && break
    s=$(stat -c %s "$HOME/big.pdf" 2> /dev/null || echo -1); sleep 0.5; done
  mv "$HOME/big.pdf" printed.pdf
  ev_quit
  cv_pdf printed.pdf; ls printed.pdf-*.png | wc -l
}
sc_thumbnailer() {   # evince-thumbnailer: the first page of each PDF at three sizes
  local f s; for f in big.pdf features.pdf; do for s in 128 256 512; do
    x evince-thumbnailer -s $s "$f" "${f%.pdf}-$s.png"; cv_pix "${f%.pdf}-$s.png"; done; done
}
