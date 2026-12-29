#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: writes a feature-rich PDF for the poppler scenarios (deterministic: fixed dates and IDs).
# Usage: mkpdf.py OUT.pdf [TTF] [JPEG]
# Base-14 and embedded TrueType text, Flate content streams, an RGB image, an optional JPEG (DCTDecode), vector
# paths with dashes/curves/clipping, an axial shading, transparency (ExtGState), a rotated page, a CropBox,
# outlines, URI and GoTo links, a text annotation, an AcroForm text field and checkbox, an embedded file,
# page labels, Info and XMP metadata.
import sys, zlib

out, ttf, jpeg = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else None), (sys.argv[3] if len(sys.argv) > 3 else None)
objs = []

def add(body):
    objs.append(body if isinstance(body, bytes) else body.encode("latin1"))
    return len(objs)

def stream(dict_extra, data, compress=True):
    if compress:
        data = zlib.compress(data, 9); dict_extra += " /Filter /FlateDecode"
    return b"<< /Length %d %s >>\nstream\n" % (len(data), dict_extra.encode()) + data + b"\nendstream"

def text_block(font, size, x, y, lines, lead=None):
    lead = lead or size * 1.2
    s = "BT /%s %g Tf %g TL %g %g Td " % (font, size, lead, x, y)
    for l in lines:
        l = l.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        s += "(%s) Tj T* " % l
    return s + "ET\n"

# fonts
f_helv = add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
f_times = add("<< /Type /Font /Subtype /Type1 /BaseFont /Times-BoldItalic /Encoding /WinAnsiEncoding >>")
f_cour = add("<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>")
fonts = "/F1 %d 0 R /F2 %d 0 R /F3 %d 0 R" % (f_helv, f_times, f_cour)
if ttf:
    data = open(ttf, "rb").read()
    ff = add(stream("/Length1 %d" % len(data), data))
    fd = add("<< /Type /FontDescriptor /FontName /DejaVuSans /Flags 32 /FontBBox [-1021 -463 1793 1232] /ItalicAngle 0 "
             "/Ascent 928 /Descent -236 /CapHeight 729 /StemV 80 /FontFile2 %d 0 R >>" % ff)
    widths = " ".join(["600"] * 95)
    f_tt = add("<< /Type /Font /Subtype /TrueType /BaseFont /DejaVuSans /FirstChar 32 /LastChar 126 /Widths [%s] "
               "/FontDescriptor %d 0 R /Encoding /WinAnsiEncoding >>" % (widths, fd))
    fonts += " /F4 %d 0 R" % f_tt

# images
w = h = 64
rgb = bytes(b for y in range(h) for x in range(w) for b in ((x * 4) % 256, (y * 4) % 256, ((x + y) * 2) % 256))
img = add(stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8" % (w, h), rgb))
gray = bytes(((x ^ y) * 8) % 256 for y in range(32) for x in range(32))
img2 = add(stream("/Type /XObject /Subtype /Image /Width 32 /Height 32 /ColorSpace /DeviceGray /BitsPerComponent 8", gray))
xobj = "/Im1 %d 0 R /Im2 %d 0 R" % (img, img2)
if jpeg:
    jd = open(jpeg, "rb").read()
    jw, jh = 0, 0
    i = 2
    while i < len(jd):
        if jd[i] == 0xFF and jd[i + 1] in (0xC0, 0xC2):
            jh, jw = int.from_bytes(jd[i + 5:i + 7], "big"), int.from_bytes(jd[i + 7:i + 9], "big"); break
        i += 2 + int.from_bytes(jd[i + 2:i + 4], "big")
    jimg = add(stream("/Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode" % (jw, jh), jd, compress=False))
    xobj += " /Im3 %d 0 R" % jimg

fn = add("<< /FunctionType 2 /Domain [0 1] /C0 [1 0 0] /C1 [0 0 1] /N 1 >>")
sh = add("<< /ShadingType 2 /ColorSpace /DeviceRGB /Coords [0 0 200 0] /Function %d 0 R /Extend [true true] >>" % fn)
gs = add("<< /Type /ExtGState /CA 0.5 /ca 0.4 /BM /Multiply >>")
res = "<< /Font << %s >> /XObject << %s >> /Shading << /Sh1 %d 0 R >> /ExtGState << /GS1 %d 0 R >> /ProcSet [/PDF /Text /ImageB /ImageC] >>" % (fonts, xobj, sh, gs)

pages_id = len(objs) + 1 + 8  # placeholder; fixed below
page_contents = []
p1 = text_block("F1", 24, 72, 740, ["bce cover: PDF test document"]) + \
     text_block("F2", 12, 72, 700, ["Times bold italic: The quick brown fox jumps over the lazy dog.",
                                    "Accented WinAnsi: caf\xe9 na\xefve r\xe9sum\xe9 \xa9 \xbd \x80 \x93quotes\x94"]) + \
     text_block("F3", 10, 72, 650, ["Courier: column1   column2   column3", "         0001      0002      0003",
                                    "         0004      0005      0006"])
if ttf:
    p1 += text_block("F4", 14, 72, 590, ["Embedded TrueType (DejaVu Sans): Hello, PDF world 0123456789"])
p1 += "q 0 0 1 RG 2 w [6 3] 0 d 72 560 m 540 560 l S Q\n"
p1 += "q 1 0 0 RG 1.5 w 100 450 m 150 520 250 380 300 450 c S Q\n"
p1 += "q 0 0.6 0 rg 320 400 120 80 re f Q q 0.2 w 0 g 320 400 120 80 re s Q\n"
p1 += "q 72 380 m 200 380 l 136 480 l h W n 0 0 200 1 re 1 0 0 120 72 380 cm /Sh1 sh Q\n"
p1 += "q /GS1 gs 1 0.5 0 rg 400 300 100 100 re f 0 0.5 1 rg 450 350 100 100 re f Q\n"
p1 += "q 128 0 0 128 72 200 cm /Im1 Do Q q 64 0 0 64 230 200 cm /Im2 Do Q\n"
if jpeg:
    p1 += "q 160 0 0 120 320 160 cm /Im3 Do Q\n"
page_contents.append(p1)
p2 = text_block("F1", 11, 72, 740, ["Page two: a longer body of text for text extraction and layout analysis."] +
                ["Line %02d: %s" % (i, " ".join("word%d" % ((i * 7 + j) % 50) for j in range(10))) for i in range(40)])
page_contents.append(p2)
p3 = text_block("F1", 14, 72, 500, ["Page three is rotated 90 degrees and has a CropBox.", "Table of numbers:"]) + \
     "".join(text_block("F3", 10, 72 + 80 * c, 440 - 14 * r, ["%6.2f" % ((r + 1) * (c + 1) * 1.25)]) for r in range(10) for c in range(5))
page_contents.append(p3)

content_ids = [add(stream("", c.encode("latin1"))) for c in page_contents]
# objects with forward references: allocate ids
n0 = len(objs)
ids = {k: n0 + i + 1 for i, k in enumerate(["pages", "page1", "page2", "page3", "annot_uri", "annot_goto", "annot_text",
                                           "field_text", "field_check", "check_ap_on", "check_ap_off", "outlines", "o1", "o2",
                                           "o3", "ef", "fs", "xmp", "info", "catalog", "acroform", "text_ap"])}
def setobj(name, body):
    while len(objs) < ids[name]: objs.append(None)
    objs[ids[name] - 1] = body.encode("latin1") if isinstance(body, str) else body

setobj("pages", "<< /Type /Pages /Kids [%d 0 R %d 0 R %d 0 R] /Count 3 >>" % (ids["page1"], ids["page2"], ids["page3"]))
setobj("page1", "<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Resources %s /Contents %d 0 R /Annots [%d 0 R %d 0 R %d 0 R %d 0 R %d 0 R] >>"
       % (ids["pages"], res, content_ids[0], ids["annot_uri"], ids["annot_goto"], ids["annot_text"], ids["field_text"], ids["field_check"]))
setobj("page2", "<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Resources %s /Contents %d 0 R >>" % (ids["pages"], res, content_ids[1]))
setobj("page3", "<< /Type /Page /Parent %d 0 R /MediaBox [0 0 595 842] /CropBox [36 36 559 806] /Rotate 90 /Resources %s /Contents %d 0 R >>"
       % (ids["pages"], res, content_ids[2]))
setobj("annot_uri", "<< /Type /Annot /Subtype /Link /Rect [72 735 400 765] /Border [0 0 0] /A << /S /URI /URI (https://example.invalid/bce) >> >>")
setobj("annot_goto", "<< /Type /Annot /Subtype /Link /Rect [72 640 300 660] /Border [0 0 1] /Dest [%d 0 R /XYZ 0 792 0] >>" % ids["page2"])
setobj("annot_text", "<< /Type /Annot /Subtype /Text /Rect [500 700 520 720] /Contents (A sticky note annotation) /T (bce) /Open false >>")
setobj("text_ap", stream("/Type /XObject /Subtype /Form /BBox [0 0 200 20] /Resources << /Font << /F1 %d 0 R >> >>" % f_helv,
                         b"/Tx BMC BT /F1 10 Tf 2 5 Td (field value) Tj ET EMC"))
setobj("field_text", "<< /Type /Annot /Subtype /Widget /FT /Tx /T (name) /V (field value) /DA (/F1 10 Tf 0 g) /Rect [72 120 272 140] /F 4 /AP << /N %d 0 R >> /P %d 0 R >>"
       % (ids["text_ap"], ids["page1"]))
setobj("check_ap_on", stream("/Type /XObject /Subtype /Form /BBox [0 0 14 14]", b"0 g 2 2 10 10 re f"))
setobj("check_ap_off", stream("/Type /XObject /Subtype /Form /BBox [0 0 14 14]", b"0 G 1 1 12 12 re S"))
setobj("field_check", "<< /Type /Annot /Subtype /Widget /FT /Btn /T (agree) /V /Yes /AS /Yes /Rect [300 120 314 134] /F 4 /AP << /N << /Yes %d 0 R /Off %d 0 R >> >> /P %d 0 R >>"
       % (ids["check_ap_on"], ids["check_ap_off"], ids["page1"]))
setobj("acroform", "<< /Fields [%d 0 R %d 0 R] /DA (/F1 10 Tf 0 g) /DR << /Font << /F1 %d 0 R >> >> >>" % (ids["field_text"], ids["field_check"], f_helv))
setobj("outlines", "<< /Type /Outlines /First %d 0 R /Last %d 0 R /Count 3 >>" % (ids["o1"], ids["o3"]))
setobj("o1", "<< /Title (Chapter 1: Title page) /Parent %d 0 R /Next %d 0 R /Dest [%d 0 R /Fit] >>" % (ids["outlines"], ids["o2"], ids["page1"]))
setobj("o2", "<< /Title (Chapter 2: Text) /Parent %d 0 R /Prev %d 0 R /Next %d 0 R /Dest [%d 0 R /FitH 700] >>" % (ids["outlines"], ids["o1"], ids["o3"], ids["page2"]))
setobj("o3", "<< /Title (Chapter 3: Rotated) /Parent %d 0 R /Prev %d 0 R /Dest [%d 0 R /XYZ null null null] >>" % (ids["outlines"], ids["o2"], ids["page3"]))
att = b"attached file contents\n" * 50
setobj("ef", stream("/Type /EmbeddedFile /Subtype /text#2Fplain /Params << /Size %d /ModDate (D:20260101000000Z) >>" % len(att), att))
setobj("fs", "<< /Type /Filespec /F (notes.txt) /UF (notes.txt) /Desc (an attachment) /EF << /F %d 0 R >> >>" % ids["ef"])
xmp = ('<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
       '<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title><rdf:Alt><rdf:li xml:lang="x-default">bce cover</rdf:li></rdf:Alt></dc:title>'
       '</rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>').encode()
setobj("xmp", stream("/Type /Metadata /Subtype /XML", xmp, compress=False))
setobj("info", "<< /Title (bce cover test) /Author (bce) /Subject (poppler coverage) /Keywords (pdf test) /Creator (mkpdf.py) /Producer (bce) "
       "/CreationDate (D:20260101000000Z) /ModDate (D:20260102000000Z) >>")
setobj("catalog", "<< /Type /Catalog /Pages %d 0 R /Outlines %d 0 R /PageMode /UseOutlines /AcroForm %d 0 R /Metadata %d 0 R "
       "/Names << /EmbeddedFiles << /Names [(notes.txt) %d 0 R] >> /Dests << /Names [(chap2) [%d 0 R /Fit]] >> >> "
       "/PageLabels << /Nums [0 << /S /r >> 1 << /S /D /St 1 /P (p-) >>] >> /ViewerPreferences << /DisplayDocTitle true >> /Lang (en-US) >>"
       % (ids["pages"], ids["outlines"], ids["acroform"], ids["xmp"], ids["fs"], ids["page2"]))

buf = bytearray(b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n")
offsets = []
for i, body in enumerate(objs):
    offsets.append(len(buf))
    buf += b"%d 0 obj\n" % (i + 1) + body + b"\nendobj\n"
xref = len(buf)
buf += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
for o in offsets:
    buf += b"%010d 00000 n \n" % o
buf += (b"trailer\n<< /Size %d /Root %d 0 R /Info %d 0 R /ID [<00112233445566778899aabbccddeeff> <00112233445566778899aabbccddeeff>] >>\nstartxref\n%d\n%%%%EOF\n"
        % (len(objs) + 1, ids["catalog"], ids["info"], xref))
open(out, "wb").write(buf)
