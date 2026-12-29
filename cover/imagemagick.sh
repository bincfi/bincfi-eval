# SPDX-License-Identifier: BSD-2-Clause
# cover/imagemagick.sh -- ImageMagick 6.9.12 Q16 (image processing in web backends: uploads, thumbnails,
# conversions; a classic source of memory-safety CVEs in parsers): convert, identify, mogrify, composite, montage
# and compare, with the coders loaded as modules (PNG, JPEG, GIF, TIFF, WebP, JPEG 2000, PSD, ICO, TGA, BMP, PNM,
# DDS, FITS, XPM, PCX, HEIC/AVIF through libheif), Ghostscript as the PDF delegate, FreeType text, the -fx
# interpreter, distortions, morphology, quantization, animation, and malformed inputs. Results are compared by
# what the images hold (identify's pixel signature %#, geometry, colorspace), never by file bytes: coders stamp
# dates. Pixel results computed with OpenMP threads are deterministic for these operations (validated on the
# original: two runs).
IM=/usr/lib/x86_64-linux-gnu/ImageMagick-6.9.12/modules-Q16
CV_PROGS=(/usr/bin/convert-im6.q16 /usr/bin/identify-im6.q16 /usr/bin/mogrify-im6.q16 /usr/bin/composite-im6.q16 /usr/bin/montage-im6.q16 /usr/bin/compare-im6.q16)
CV_PREWARM=(/usr/bin/gs /usr/bin/dash)
CV_MANIFESTS=("$IM/coders/*.so" "$IM/filters/*.so")
CV_TIMEOUT=600

C=/usr/bin/convert-im6.q16; I=/usr/bin/identify-im6.q16
cv_setup() {   # inputs made by the original: a photo-like image, a plasma, a gradient, text, a small animation
  $C -size 320x240 -seed 42 plasma:fractal -blur 0x1 photo.png
  $C rose: -resize 200% rose.png; $C logo: -resize 50% logo.png; $C -size 256x64 gradient:navy-orange grad.png
  $C -size 64x64 xc:none -fill red -draw 'circle 32,32 32,8' dot.png
  $C -delay 10 -size 64x64 xc:white \( +clone -fill blue -draw 'rectangle 8,8 40,40' \) \( +clone -fill green -draw 'circle 32,32 32,20' \) -loop 0 anim.gif
  head -c 1200 photo.png > trunc.png; $C photo.png -quality 80 photo.jpg; head -c 3000 photo.jpg > trunc.jpg
  printf 'GIF89a\x40\x00\x40\x00\xf7\x00\x00' > bad.gif; printf 'P6\n99999 99999\n255\n' > huge.ppm
  printf '%s\n' 'not an image at all' > text.png
}
sig() { local f; for f in "$@"; do x "$I" -format "$(basename "$f"): %m %wx%h %[colorspace] %[channels] q%q %#\n" "$f" 2>&1 | head -3; done; }   # what an image holds

sc_formats() {   # PNG -> every writable coder -> back, pixel signatures and lossy formats' geometry
  local f; for f in png gif tiff bmp ppm pgm pcx tga xpm ico dds psd fits webp jp2 jpg; do
    x $C photo.png -resize 128x96 "$TMPDIR/o.$f"; echo "[$f rc=$?]"; sig "$TMPDIR/o.$f"; done
  step "TIFF compressions, 16-bit PNG, lossless WebP, progressive JPEG"
  x $C photo.png -compress LZW "$TMPDIR/l.tif"; x $C photo.png -compress Zip -depth 16 "$TMPDIR/z.tif"; x $C photo.png -depth 16 "$TMPDIR/d16.png"
  x $C photo.png -define webp:lossless=true "$TMPDIR/ll.webp"; x $C photo.png -interlace Plane -quality 70 "$TMPDIR/pj.jpg"
  sig "$TMPDIR/l.tif" "$TMPDIR/z.tif" "$TMPDIR/d16.png" "$TMPDIR/ll.webp" "$TMPDIR/pj.jpg"
  step "HEIC and AVIF through libheif"; x $C photo.png -quality 50 "$TMPDIR/h.avif"; echo "[avif rc=$?]"; [ -s "$TMPDIR/h.avif" ] && x $I -format '%m %wx%h\n' "$TMPDIR/h.avif"
  step "PDF through the Ghostscript delegate"; x $C photo.png -resize 50% "$TMPDIR/p.pdf"; echo "[pdf rc=$?]"; x $C -density 72 "$TMPDIR/p.pdf" -alpha off "$TMPDIR/back.png"; echo "[pdf read rc=$?]"; sig "$TMPDIR/back.png"; }
sc_transforms() {
  local op; while read -r op; do x $C photo.png $op "$TMPDIR/t.png"; echo "[$op rc=$?]"; sig "$TMPDIR/t.png"; done <<'EOF'
-resize 50% -filter Lanczos
-resize 640x480! -filter Mitchell
-crop 100x80+20+30 +repage
-rotate 33 -background black
-flip -flop -transpose
-blur 0x3
-sharpen 0x2 -unsharp 0x1+1+0.05
-edge 2 -negate
-emboss 2
-charcoal 2
-swirl 120 -implode 0.4
-wave 8x64
-distort Perspective 0,0,20,10,319,0,300,0,0,239,0,239,319,239,319,200
-distort Barrel 0.0,0.0,-0.3,1.3
-morphology Erode Disk:3
-morphology Convolve Sobel:90
-colorspace Lab -separate +append
-colorspace Gray -level 10%,90%
-auto-level -normalize -contrast-stretch 2%x1%
-posterize 4
-colors 16 -dither FloydSteinberg
-fx (r+g+b)/3*sin(i/10)
-modulate 110,40,200 -sepia-tone 80%
-statistic Median 5x5
-fft -ift
EOF
}
sc_text_draw() {
  local F=/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf
  x $C -size 400x200 xc:white -font "$F" -pointsize 28 -fill navy -annotate +20+60 'binCFI: protected' \
    -stroke red -strokewidth 3 -fill none -draw 'circle 300,120 340,150' -draw 'bezier 20,180 120,80 220,190 380,100' \
    -fill '#3a3' -stroke none -draw 'polygon 30,100 90,90 70,150' -draw "roundrectangle 150,100 260,170 12,12" "$TMPDIR/d.png"; sig "$TMPDIR/d.png"
  x $C -font "$F" -pointsize 18 -background lightyellow label:'Label with UTF-8: café, Ελληνικά' "$TMPDIR/l.png"; sig "$TMPDIR/l.png"
  x $C -font "$F" -size 220x -background white caption:'Caption text that wraps over several lines inside a fixed width box' "$TMPDIR/c.png"; sig "$TMPDIR/c.png"
  x $C -size 300x100 -seed 7 plasma:red-blue -font "$F" -pointsize 40 -gravity center -fill white -annotate 0 'tiled' -wave 5x50 "$TMPDIR/w.png"; sig "$TMPDIR/w.png"; }
sc_composite_montage() {
  local m; for m in Over Multiply Screen Overlay Difference Dissolve; do x /usr/bin/composite-im6.q16 -compose $m -gravity center dot.png photo.png "$TMPDIR/k.png"; echo "[$m rc=$?]"; sig "$TMPDIR/k.png"; done
  x /usr/bin/montage-im6.q16 -font /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf -label '%f' photo.png rose.png logo.png grad.png dot.png -tile 3x -geometry 96x72+4+4 -background gray90 "$TMPDIR/m.png"; sig "$TMPDIR/m.png"
  x $C photo.png rose.png -append grad.png +append -flatten "$TMPDIR/a.png"; sig "$TMPDIR/a.png"
  step "animation: coalesce, optimize, frames"; x $C anim.gif -coalesce "$TMPDIR/co.gif"; x $C "$TMPDIR/co.gif" -layers Optimize "$TMPDIR/op.gif"
  x $I -format '%s %wx%h%X%Y %T\n' "$TMPDIR/co.gif" "$TMPDIR/op.gif"; x $C anim.gif -coalesce "$TMPDIR/fr-%d.png"; sig "$TMPDIR"/fr-*.png; }
sc_identify_compare() {
  x $I photo.png rose.png anim.gif photo.jpg; x $I -verbose photo.jpg | grep -vE 'date:|Filesize|Elapsed|User time|Pixels per second|Artifacts|filename|Image: |Version'
  x $I -format '%f %[fx:mean] %[fx:standard_deviation] %[opaque] %k colors\n' photo.png rose.png logo.png
  local m; for m in AE RMSE PSNR MAE NCC; do x /usr/bin/compare-im6.q16 -metric $m photo.png photo.jpg "$TMPDIR/diff.png" 2>&1; echo " [$m rc=$?]"; done; sig "$TMPDIR/diff.png"; }
sc_mogrify_batch() {
  mkdir b; cp photo.png rose.png logo.png grad.png dot.png b/
  x /usr/bin/mogrify-im6.q16 -path b -format jpg -resize 64x64 -quality 85 b/*.png; echo "[mogrify rc=$?]"
  x /usr/bin/mogrify-im6.q16 -strip -thumbnail 32x32^ -gravity center -extent 32x32 b/*.png; echo "[thumbnail rc=$?]"
  for f in b/*.jpg b/*.png; do sig "$f"; done; rm -f b/*.jpg; ls b; }
sc_malformed_input() {   # parsers fed truncated and hostile files: they must fail the same way
  local f; for f in trunc.png trunc.jpg bad.gif huge.ppm text.png; do x $I "$f" 2>&1 | sed 's/@ [a-z]*\/[a-z_]*\.c\/[A-Za-z]*\/[0-9]*/@ SRC/'; echo "[$f rc=$?]"
    x $C "$f" "$TMPDIR/out.png" 2>&1 | sed 's/@ [a-z]*\/[a-z_]*\.c\/[A-Za-z]*\/[0-9]*/@ SRC/'; echo "[convert $f rc=$?]"; done
  x $C -limit memory 16MiB -limit disk 0 -size 20000x20000 xc:white "$TMPDIR/big.png" 2>&1 | sed 's/@ [a-z]*\/[a-z_]*\.c\/[A-Za-z]*\/[0-9]*/@ SRC/'; echo "[limits rc=$?]"; }
