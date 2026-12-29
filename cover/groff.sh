# SPDX-License-Identifier: BSD-2-Clause
# cover/groff.sh -- groff 1.23 (groff-base: troff, grotty, grops, tbl, eqn, pic, preconv, soelim, grog, nroff)
# and man-db's man -l, which runs the whole pipeline as followed children. binCFI's tests/apps runs the stages
# one by one on one man page. Here: the groff driver (all stages as children), man/mdoc/www macros, raw troff
# (strings, registers, diversions, traps, loops, environments, translations, hyphenation, fields, conditionals),
# -Tutf8/-Tascii/-Tlatin1/-Tps outputs, pic in PostScript, intermediate output (-Z), warnings.
CV_PROGS=(/usr/bin/groff /usr/bin/troff /usr/bin/grotty /usr/bin/grops /usr/bin/tbl /usr/bin/eqn /usr/bin/pic /usr/bin/preconv /usr/bin/soelim /usr/bin/man)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/perl /usr/bin/cat /usr/bin/col /usr/libexec/man-db/zsoelim /usr/libexec/man-db/manconv /usr/libexec/man-db/globbing /usr/bin/locale /usr/bin/iconv)   # nroff and grog are scripts: their interpreters are here
CV_MANIFESTS=(gconv)
cv_setup() {
  cat > page.1 <<'EOF'
.TH BCE 1 "2026-01-01" "bce 1.0" "User Commands"
.SH NAME
bce \- coverage test page with \fBbold\fP, \fIitalic\fP and \f(CWconstant\fP fonts
.SH SYNOPSIS
.B bce
.RB [ \-v ]
.RI [ file ...]
.SH DESCRIPTION
Some text with special characters: \(em \(en \(bu \(co \(rg \(de \(+- \(mu \(di \(<= \(>= \(!= \(*a\(*b\(*g \[u263A] \[u20AC] "quoted" `ticks'.
Hyphenation of supercalifragilisticexpialidocious internationalization incomprehensibilities.
.PP
.TS
box center tab(;);
cb | cb | cb
l | n | r .
Name;Value;Note
_
alpha;1.5;first
beta;22.25;second row
T{
a text block that wraps inside the cell
T};333;x
.TE
.PP
An equation:
.EQ
x = {-b +- sqrt {b sup 2 - 4ac}} over 2a
.EN
and inline sums
.EQ
sum from i=0 to inf x sub i sup 2
.EN
.SS Options
.TP
.B \-v
Verbose.
.IP \(bu 2
bullet item one
.IP \(bu 2
bullet item two
.RS
.nf
preformatted   text
  stays
.fi
.RE
.UR https://example.invalid/
a link
.UE
.SH SEE ALSO
.BR groff (1),
.BR man (7)
EOF
  cat > mdoc.1 <<'EOF'
.Dd January 1, 2026
.Dt BCEDOC 1
.Os
.Sh NAME
.Nm bcedoc
.Nd an mdoc page
.Sh SYNOPSIS
.Nm
.Op Fl abc
.Op Fl o Ar file
.Ar
.Sh DESCRIPTION
The
.Nm
utility does
.Em nothing
with
.Sy style .
.Bl -tag -width Ds
.It Fl a
All.
.It Fl o Ar file
Output to
.Ar file .
.El
.Bl -enum
.It
first
.It
second
.El
.Sh SEE ALSO
.Xr mdoc 7
EOF
  cat > raw.tr <<'EOF'
.ll 60n
.ds greet Hello from a string
.nr cnt 0 1
.de LOOP
.  while \\n[cnt]<5 \{\
.    nop item \\n+[cnt]
.    br
.  \}
..
\*[greet].
.br
.LOOP
.di saved
This text was diverted and is replayed later.
.br
.di
.ie \n(.g groff is running
.el not groff
.br
.ev 1
.ll 30n
.ad r
Right adjusted in environment one with a shorter line length.
.br
.ev
.tr aA
translated letters a
.tr aa
.br
.ta 10n 20n R 30n
a\tb\tc\td
.br
.nr x 17
.nr y (\nx*3+5)%7
Arithmetic: \ny, width of word \w'word', register format \n(.s.
.br
.saved
.hy 1
.hla en
Hyphenate: characteristically uncharacteristically disproportionately.
.br
.sp 2
.ce 1
centered line
.fl
.tm message to stderr from troff
EOF
  printf '.PS\nbox "start"; arrow; circle "mid"; arrow; ellipse "end"\nline from 1st box.s down 0.5 then right 2\nspline right 1 then up 1 then right 1\n.PE\n' > fig.pic
  printf '.so page.1\n' > so.1; printf '.TH LAT 1\n.SH NAME\nlat \\- caf\xe9 na\xefve\n' > latin1.1; printf '.TH WWW 7\n.mso www.tmac\n.SH LINKS\n.URL https://example.invalid "example"\n.MTO x@example.invalid "mail"\n' > www.7
}
R() { x "$@"; local rc=$?; [ $rc = 0 ] || echo "[${1##*/} rc=$rc]"; }
sc_man_ttys() { local t; for t in utf8 ascii latin1; do R groff -man -t -e -T$t page.1 | md5sum; done; R groff -man -t -e -Tutf8 page.1 | col -b | head -40; R groff -mandoc -Tascii mdoc.1 | col -b; R nroff -man -t page.1 | col -b | tail -8; }
sc_ps_pic() { R groff -man -t -e -Tps page.1 | grep -v -E 'CreationDate|^%%Creator' | md5sum; R groff -p -Tps fig.pic | grep -v -E 'CreationDate|^%%Creator' | md5sum; R groff -p -Tutf8 fig.pic 2>&1 | head -3
  R pic fig.pic | head -5; R pic -t fig.pic | head -3; R eqn -Tps < page.1 | grep -c '^\.'; R tbl page.1 | grep -c '^\.'; R groff -man -t -Tps -dpaper=a4 -P-pa4 page.1 | grep -m1 BoundingBox; }
sc_raw_troff() { R groff -Tutf8 raw.tr 2>&1; R groff -Z -Tascii raw.tr 2>/dev/null | md5sum; R troff -Tutf8 raw.tr 2>/dev/null | R grotty | col -b | head -10; R groff -ww -Tutf8 -z raw.tr 2>&1 | head -3; R groff -a -Tascii raw.tr 2>/dev/null | head -8; R groff -Tutf8 -rS11 -dX=val raw.tr 2>/dev/null | md5sum; }
sc_preconv_soelim_grog() { R preconv -e latin1 latin1.1 | head -3; R groff -k -Kutf8 -man -Tutf8 page.1 | md5sum; R groff -k -Klatin1 -man -Tutf8 latin1.1 | col -b; R preconv -d latin1.1 2>&1 | head -3; R soelim so.1 | head -2; R groff -s -man -t -e -Tascii so.1 | md5sum
  R grog page.1 mdoc.1 fig.pic; R groff -man -Tutf8 www.7 | col -b; R groff -V -man -t -e -Tutf8 page.1; R groff -man -Tutf8 nonexistent.1 2>&1 | head -1; R groff -v 2>&1 | head -1; }
sc_man_pipeline() { export MANPAGER=cat MANWIDTH=72 MAN_KEEP_FORMATTING=0 MANOPT= MANSECT=; R man -l page.1 | col -b | md5sum; R man -l -Tutf8 mdoc.1 | col -b | head -12; R man -l -Tps page.1 | grep -v -E 'CreationDate|^%%Creator' | md5sum
  R man --warnings -l page.1 2>&1 > /dev/null | head -3; R man -l -E latin1 latin1.1 | col -b; R man -l so.1 | col -b | md5sum; R man -P 'head -5' -l mdoc.1 | col -b; }
