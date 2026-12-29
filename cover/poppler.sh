# SPDX-License-Identifier: BSD-2-Clause
# cover/poppler.sh -- poppler 24.02 utilities (Splash, cairo, FreeType, libjpeg, libpng, libtiff, lcms, NSS).
# binCFI's tests/apps renders a generated PDF with pdftotext/pdfinfo/pdftoppm/pdftocairo/pdffonts/pdftohtml.
# Here the PDF (cover/srv/mkpdf.py) has an embedded TrueType font, RGB/gray/JPEG images, shadings,
# transparency, a rotated cropped page, outlines, links, a form, an attachment and metadata; plus a PDF that
# cairo wrote. Every output format of pdftoppm/pdftocairo/pdftops/pdftohtml, text layouts, image extraction,
# split/merge, attachments, signatures, page ranges, crops and scales.
CV_PROGS=(/usr/bin/pdftotext /usr/bin/pdfinfo /usr/bin/pdftoppm /usr/bin/pdftocairo /usr/bin/pdftops /usr/bin/pdffonts /usr/bin/pdfimages
          /usr/bin/pdftohtml /usr/bin/pdfseparate /usr/bin/pdfunite /usr/bin/pdfdetach /usr/bin/pdfattach /usr/bin/pdfsig)
cv_setup() { python3 -I "$CV_ROOT/cover/srv/mkpdf.py" a.pdf /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf && pdftoppm -jpeg -r 20 -f 1 -l 1 a.pdf j
  python3 -I "$CV_ROOT/cover/srv/mkpdf.py" doc.pdf /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf j-1.jpg; rm -f a.pdf j-1.jpg; pdftocairo -pdf doc.pdf cairo.pdf; printf 'attach me\n' > att.txt; }
# files that embed the time of the run (cairo's PS/EPS CreationDate, a new /ID or date from pdfseparate, pdfunite,
# pdfattach, pdftocairo -pdf): the scenarios print what matters of them (pdfinfo, counts), the bytes are not compared
CV_IGNORE=(o.eps o.pdf 'pg-*.pdf' u.pdf withatt.pdf again.pdf signed.pdf)
P() { x "$@"; local rc=$?; [ $rc = 0 ] || echo "[${1##*/} rc=$rc]"; }
H() { sha256sum "$@" | cut -c1-16; }
sc_info_fonts_text() { P pdfinfo doc.pdf | grep -v 'File size'; P pdfinfo -box -f 1 -l 3 doc.pdf | grep -E 'Page +[0-9]'; P pdfinfo -meta doc.pdf | head -3; P pdfinfo -dests doc.pdf; P pdfinfo -url doc.pdf; P pdfinfo -js doc.pdf
  P pdffonts doc.pdf; P pdffonts -subst cairo.pdf | tail -n +3 | awk '{print $2, $3, $4, $5}'; P pdftotext doc.pdf - | md5sum; P pdftotext -layout -f 2 -l 2 doc.pdf - | head -6; P pdftotext -raw -l 1 doc.pdf -
  P pdftotext -bbox-layout -f 1 -l 1 doc.pdf - | grep -c '<word'; P pdftotext -htmlmeta -enc Latin1 -nopgbrk doc.pdf - | md5sum; P pdftotext -x 50 -y 600 -W 400 -H 200 -f 1 -l 1 doc.pdf -; P pdftotext -tsv -f 3 -l 3 doc.pdf - | wc -l
  P pdftotext -enc UTF-8 cairo.pdf - | md5sum; P pdfinfo cairo.pdf | grep -E 'Pages|Page size|Page rot'; P pdfinfo nonexistent.pdf; echo garbage > bad.pdf; P pdfinfo bad.pdf; }
sc_raster_splash() { P pdftoppm -png -r 50 doc.pdf p; H p-*.png; P pdftoppm -jpeg -jpegopt quality=80 -r 30 -f 2 -l 2 doc.pdf j; H j-*.jpg; P pdftoppm -tiff -tiffcompression lzw -r 20 -f 1 -l 1 doc.pdf t; ls t-*
  P pdftoppm -mono -r 40 -f 1 -l 1 doc.pdf - | H; P pdftoppm -gray -scale-to 200 -f 3 -l 3 doc.pdf - | H; P pdftoppm -r 72 -x 50 -y 50 -W 200 -H 150 -f 1 -l 1 -png doc.pdf - | H; P pdftoppm -aa no -aaVector no -r 30 -f 1 -l 1 doc.pdf - | H
  P pdftoppm -cropbox -r 30 -f 3 -l 3 -png doc.pdf - | H; P pdftoppm -singlefile -r 25 -png doc.pdf single; H single.png; P pdftoppm -hide-annotations -r 30 -f 1 -l 1 doc.pdf - | H; P pdftoppm -thinlinemode solid -r 30 -f 1 -l 1 doc.pdf - | H
  P pdftoppm -png -r 40 cairo.pdf c; H c-*.png; P pdftoppm -sep 2>&1 | head -1; }
sc_cairo_outputs() { P pdftocairo -png -r 40 doc.pdf cp; H cp-*.png; P pdftocairo -svg -f 1 -l 1 doc.pdf s.svg; grep -c '<path' s.svg; P pdftocairo -jpeg -r 20 -f 2 -l 2 doc.pdf cj; H cj-*.jpg; P pdftocairo -tiff -r 20 -f 3 -l 3 doc.pdf ct; ls ct-*
  P pdftocairo -ps doc.pdf o.ps; grep -v -E 'CreationDate|^%%Creator' o.ps | H; P pdftocairo -eps -f 1 -l 1 doc.pdf o.eps; grep -c showpage o.eps; P pdftocairo -pdf -f 2 -l 3 doc.pdf o.pdf; pdfinfo o.pdf | grep -E '^Pages|Page size'
  P pdftocairo -png -transp -r 20 -f 1 -l 1 doc.pdf tr; H tr-*.png; P pdftocairo -png -scale-to 150 -antialias best -f 1 -l 1 doc.pdf sc; H sc-*.png; P pdftocairo -ps -paper A4 -expand -f 1 -l 1 doc.pdf pa.ps; grep -c -E '^%%(Page|DocumentMedia)' pa.ps; rm -f pa.ps; rm -f o.ps; }
sc_ps_html() { P pdftops doc.pdf o.ps; grep -v -E 'CreationDate|^%%Title|^%%For' o.ps | H; P pdftops -level2 -f 1 -l 1 doc.pdf l2.ps; grep -c -E '^%%Page:' l2.ps; P pdftops -level3sep -f 1 -l 1 doc.pdf l3.ps; grep -c Separation l3.ps
  P pdftops -eps -f 2 -l 2 doc.pdf p.eps; head -1 p.eps; P pdftops -paper A4 -expand -f 3 -l 3 doc.pdf a4.ps; grep -m1 BoundingBox a4.ps; P pdftops -optimizecolorspace -passfonts doc.pdf - | grep -c -i font
  P pdftohtml -stdout -i -noframes doc.pdf | grep -v -E 'meta name="date"|meta name="generator"' | H; P pdftohtml -xml -i -stdout doc.pdf | grep -c '<text'; P pdftohtml -s -i -q doc.pdf single; ls single*; P pdftohtml -c -i -q -f 1 -l 1 doc.pdf cx; ls cx* | head -5
  P pdftohtml -xml -q -fontfullname -hidden doc.pdf xf; grep -c fontspec xf.xml; P pdftohtml -q -i -noframes -nodrm -enc Latin1 cairo.pdf lat; H lat.html; rm -f o.ps l3.ps; }
sc_images_split_attach() { P pdfimages -list doc.pdf; P pdfimages -png doc.pdf im; H im-*; P pdfimages -j -f 1 -l 1 doc.pdf ij; ls ij-*; P pdfimages -all doc.pdf ia; ls ia-*; P pdfimages -tiff -p doc.pdf ip; ls ip-*
  P pdfseparate -f 1 -l 3 doc.pdf pg-%d.pdf; for f in pg-*.pdf; do pdfinfo $f | grep -E '^Pages|Page size'; done; P pdfunite pg-3.pdf pg-1.pdf cairo.pdf u.pdf; pdfinfo u.pdf | grep -E '^Pages|Page rot'; pdftotext -l 1 u.pdf - | head -2
  P pdfdetach -list doc.pdf; mkdir det; P pdfdetach -saveall -o det doc.pdf 2>&1; ls det; P pdfdetach -save 1 -o one.txt doc.pdf; H one.txt; P pdfattach doc.pdf att.txt withatt.pdf; P pdfdetach -list withatt.pdf; P pdfattach -replace withatt.pdf att.txt again.pdf; P pdfdetach -list again.pdf
  P pdfsig doc.pdf; P pdfsig -dump cairo.pdf; P pdfsig -nocert -add-signature doc.pdf signed.pdf 2>&1 | head -2; }
