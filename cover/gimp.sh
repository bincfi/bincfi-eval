# SPDX-License-Identifier: BSD-2-Clause
# cover/gimp.sh -- GIMP 2.10.36 (GTK 2, GEGL 0.4 and babl with their dlopen'd operation and format modules; each
# file format and Script-Fu is a plug-in: a separate program GIMP starts and talks to over pipes, followed by
# binCFI). Bin-CFI's paper (Figure 7) ran gimp-2.6: "load jpg picture, crop, blur, sharpen, etc.". These load a
# JPEG and crop, blur (gaussian), sharpen (unsharp mask), adjust levels and hue/saturation, fill a selection, draw
# text (pango/fontconfig/harfbuzz), scale, rotate, emboss, then export PNG, JPEG, TIFF, GIF, WebP, BMP and load
# them back: in batch mode, and in the GUI on a private X display, where a rectangle is selected with the mouse
# and the filters arrive through Script-Fu's server (cover/srv/sfclient.py: commands sent while the GUI runs).
# babl picks its pixel-format conversions by timing candidates at run time (cached in ~/.cache/babl): fast paths
# within its tolerance round differently, so a fresh home, or a slower protected run, could pick others and change
# a few pixels. BABL_TOLERANCE=0 admits exact conversions only: with it the results are the same in every run, with
# GEGL's default threads too. Images are compared by their pixels (cv_pix): GIMP writes the time and random ids
# into Exif/XMP metadata.
CV_PROGS=(/usr/bin/gimp-2.10 /usr/bin/gimp-console-2.10)
CV_PREWARM=($(for f in /usr/lib/gimp/2.0/plug-ins/*/* /usr/lib/gimp/2.0/extensions/*/*; do
                [ -f "$f" ] && [ "$(head -c 4 "$f" 2> /dev/null | tr -d '\0')" = $'\x7fELF' ] && echo "$f"; done))
CV_MANIFESTS=(gconv "/usr/lib/gimp/2.0/modules/*.so" "/usr/lib/x86_64-linux-gnu/babl-0.1/*.so" "/usr/lib/x86_64-linux-gnu/gegl-0.4/*.so"
              "/usr/lib/x86_64-linux-gnu/libheif/plugins/*.so" "/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/*.so"
              "/usr/lib/x86_64-linux-gnu/gtk-2.0/2.10.0/immodules/*.so"
              "/usr/lib/x86_64-linux-gnu/gio/modules/*.so")
CV_IGNORE=('*.out.*')
CV_TIMEOUT=300
CV_FILTER='s/\(([a-z0-9.-]+):[0-9]+\)/(\1:PID)/g; s/[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3,6}/TIME/g'

cv_setup() {
  convert -seed 7 -size 800x600 plasma:fractal -quality 92 in.jpg
  cat > ops.scm <<'EOF'
; the paper's operations on a JPEG, and more; every export format loaded back
(define (bce-ops in out)
  (let* ((img (car (gimp-file-load RUN-NONINTERACTIVE in in)))
         (drw (car (gimp-image-get-active-drawable img))))
    (gimp-image-crop img 500 400 120 80)
    (plug-in-gauss RUN-NONINTERACTIVE img drw 6 6 0)
    (plug-in-unsharp-mask RUN-NONINTERACTIVE img drw 4 0.9 0)
    (gimp-drawable-levels drw HISTOGRAM-VALUE 0.1 0.9 TRUE 1.2 0 1 TRUE)
    (gimp-drawable-hue-saturation drw HUE-RANGE-ALL 30 0 -20 0)
    (gimp-image-select-ellipse img CHANNEL-OP-REPLACE 50 50 200 150)
    (gimp-context-set-foreground '(200 30 30))
    (gimp-drawable-edit-fill drw FILL-FOREGROUND)
    (gimp-selection-none img)
    (gimp-text-fontname img -1 20 300 "binCFI" 0 TRUE 48 PIXELS "Sans")
    (set! drw (car (gimp-image-flatten img)))
    (gimp-image-scale img 250 200)
    (gimp-image-rotate img ROTATE-90)
    (plug-in-emboss RUN-NONINTERACTIVE img drw 30 45 4 1)
    (set! drw (car (gimp-image-get-active-drawable img)))
    (file-png-save2 RUN-NONINTERACTIVE img drw (string-append out ".out.png") "png" 0 9 0 0 0 0 0 0 0)
    (file-jpeg-save RUN-NONINTERACTIVE img drw (string-append out ".out.jpg") "jpg" 0.85 0 1 0 "" 0 1 0 2)
    (file-tiff-save RUN-NONINTERACTIVE img drw (string-append out ".out.tif") "tif" 1)
    (file-bmp-save RUN-NONINTERACTIVE img drw (string-append out ".out.bmp") "bmp")
    (file-webp-save RUN-NONINTERACTIVE img drw (string-append out ".out.webp") "webp" 0 1 90 100 0 0 0 0 0 0 0 0 0)
    (gimp-image-convert-indexed img CONVERT-DITHER-NONE CONVERT-PALETTE-GENERATE 64 FALSE FALSE "")
    (set! drw (car (gimp-image-get-active-drawable img)))
    (file-gif-save RUN-NONINTERACTIVE img drw (string-append out ".out.gif") "gif" 0 0 0 0)
    (gimp-image-delete img)
    (for-each (lambda (ext)
                (let* ((f (string-append out ".out." ext)) (i (car (gimp-file-load RUN-NONINTERACTIVE f f))))
                  (gimp-message (string-append ext ": " (number->string (car (gimp-image-width i))) "x"
                                               (number->string (car (gimp-image-height i)))))
                  (gimp-image-delete i)))
              '("png" "jpg" "tif" "bmp" "webp" "gif"))))
EOF
}
gimp_home() { export BABL_TOLERANCE=0; }   # GIMP's own first run makes ~/.config/GIMP (a user installation)
GB() { x gimp-console-2.10 -i -n -d --console-messages -b "$1" -b '(gimp-quit 0)' 2> gimp.err; local rc=$?
  grep -v -e '^using gegl copy$' -e 'GeglBuffers leaked' -e 'gegl_tile_cache_destroy' gimp.err; rm -f gimp.err; return $rc; }

sc_batch_ops() {   # gimp-console in batch mode: the operations and every format
  gimp_home
  GB "(begin (load \"$PWD/ops.scm\") (bce-ops \"in.jpg\" \"ops\"))"
  cv_pix ops.out.*
}
sc_batch_gui_binary() {   # the same through the GUI program in batch mode (gimp-2.10 -i: no display needed)
  gimp_home
  x gimp-2.10 -i -n -d --console-messages -b "(begin (load \"$PWD/ops.scm\") (bce-ops \"in.jpg\" \"gui\"))" -b '(gimp-quit 0)' 2> gimp.err
  grep -v -e '^using gegl copy$' -e 'GeglBuffers leaked' -e 'gegl_tile_cache_destroy' gimp.err; rm -f gimp.err
  cv_pix gui.out.*
}
sc_batch_one_thread() {   # GEGL on one thread (gimprc num-processors 1): the same pixels as with many
  gimp_home; mkdir -p "$HOME/.config/GIMP/2.10"; echo '(num-processors 1)' > "$HOME/.config/GIMP/2.10/gimprc"
  GB "(begin (load \"$PWD/ops.scm\") (bce-ops \"in.jpg\" \"one\"))"
  cv_pix one.out.*
}
sc_gui_select_filters() {   # the GUI: a rectangle selected with the mouse; crop, filters and export through Script-Fu's server
  cv_gui || return
  gimp_home
  local P=$CV_PORT
  x gimp-2.10 -n -d in.jpg -b "(plug-in-script-fu-server RUN-NONINTERACTIVE \"127.0.0.1\" $P \"\")" 2> gimp.err & local GP=$!
  # the image window (its title names the imported file), not the splash screen, which has the same class and
  # goes away; raised above the toolbox and the dock (no window manager), at 0,0, so the drag lands on the canvas
  local W; W=$(cv_win '^\[in\] \(imported\)' 60) || return; cv_wait_port "$P" || return
  xdotool windowmove "$W" 0 0; xdotool windowsize "$W" 1280 1000; xdotool windowraise "$W"; sleep 2; xdotool windowfocus --sync "$W"
  echo "image window: $(cv_title "$W" | sed -E 's/-[0-9.]+ \(/ (/')"
  cv_shot opened
  cv_key r; xdotool mousemove 400 300; sleep 0.3; xdotool mousedown 1
  local m; for m in $(seq 1 12); do xdotool mousemove $((400 + m * 25)) $((300 + m * 20)); sleep 0.05; done
  xdotool mouseup 1; sleep 0.5
  python3 -I "$CV_ROOT/cover/srv/sfclient.py" "$P" \
    '(let* ((img (vector-ref (cadr (gimp-image-list)) 0))) (gimp-selection-bounds img))' \
    '(let* ((img (vector-ref (cadr (gimp-image-list)) 0)) (b (gimp-selection-bounds img)) (d (car (gimp-image-get-active-drawable img))))
       (gimp-image-crop img (- (cadddr b) (cadr b)) (- (car (cddddr b)) (caddr b)) (cadr b) (caddr b))
       (plug-in-gauss RUN-NONINTERACTIVE img d 5 5 0) (plug-in-unsharp-mask RUN-NONINTERACTIVE img d 3 0.8 0)
       (gimp-image-flip img ORIENTATION-HORIZONTAL) (gimp-selection-none img) (gimp-displays-flush)
       (list (car (gimp-image-width img)) (car (gimp-image-height img))))' \
    "(let* ((img (vector-ref (cadr (gimp-image-list)) 0)) (d (car (gimp-image-get-active-drawable img))))
       (file-png-save2 RUN-NONINTERACTIVE img d \"$PWD/selected.out.png\" \"png\" 0 9 0 0 0 0 0 0 0) (gimp-image-clean-all img))"
  sleep 1; xdotool windowfocus --sync "$W"; cv_key 1; cv_shot filtered
  # the undo brings the selection back, whose outline is animated: hidden for the screenshot (View, Show Selection)
  cv_key ctrl+z; cv_key ctrl+t; cv_shot undone; cv_key ctrl+t; cv_key ctrl+y
  python3 -I "$CV_ROOT/cover/srv/sfclient.py" "$P" '(let* ((img (vector-ref (cadr (gimp-image-list)) 0))) (gimp-image-clean-all img))' > /dev/null
  xdotool windowfocus --sync "$W"; cv_key ctrl+q; cv_exit "$GP" 30
  grep -v -e '^using gegl copy$' -e 'GeglBuffers leaked' -e 'gegl_tile_cache_destroy' gimp.err; rm -f gimp.err
  cv_pix selected.out.png
}
