# SPDX-License-Identifier: BSD-2-Clause
# cover/file.sh -- file 5.45 (libmagic, its compiled database, decompressors). Not in binCFI's suite. Many file
# types (ELF variants, archives, images, PDF, SQLite, scripts, text encodings), MIME output, -z (compressed
# contents), -k, -L/-h, special files, a custom magic file and -C compilation, --extension, -e exclusions.
CV_PROGS=(/usr/bin/file)
cv_setup() { cp /usr/bin/ls elf_pie; cp /usr/lib/x86_64-linux-gnu/libc.so.6 libc.so; cp /usr/lib/x86_64-linux-gnu/crt1.o crt1.o 2>/dev/null; ar rc lib.a crt1.o 2>/dev/null
  printf '#!/bin/sh\necho hi\n' > s.sh; printf '#!/usr/bin/env python3\nprint(1)\n' > p.py; printf '<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg"/>\n' > i.svg
  printf '\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x10\x00\x00\x00\x10\x08\x02\x00\x00\x00\x90\x91h6' > i.png; printf 'GIF89a\x10\x00\x10\x00\x80\x00\x00' > i.gif; printf '\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01' > i.jpg
  printf '%%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%%%EOF\n' > d.pdf; seq 1 1000 | gzip -n > n.gz; seq 1 1000 | xz > n.xz; seq 1 1000 | bzip2 > n.bz2; tar cf a.tar s.sh p.py; gzip -nc a.tar > a.tgz
  sqlite3 db.sqlite 'create table t(x); insert into t values (1);' 2>/dev/null || printf 'SQLite format 3\0' > db.sqlite; printf 'caf\xe9\n' > latin1.txt; printf '\xff\xfeh\x00i\x00\n\x00' > u16.txt; printf 'plain ascii\r\nwith crlf\r\n' > crlf.txt
  printf 'héllo wörld\n' > utf8.txt; printf '{"a": [1, 2]}\n' > j.json; printf 'PK\x03\x04\x14\x00\x00\x00' > z.zip; ln -s s.sh link.sh; mkdir dir; : > empty
  printf '0\tstring\tBCEMAGIC\tbce test format\n>8\tbyte\tx\tversion %%d\n!:mime application/x-bce\n!:ext bce\n' > my.magic; printf 'BCEMAGIC\x07rest' > t.bce; }
F() { x file "$@"; local rc=$?; [ $rc = 0 ] || echo "[file rc=$rc]"; }
sc_types() { F -- * | sed 's/BuildID\[sha1\]=[0-9a-f]*/BuildID/'; }
sc_mime_options() { F -i -- * ; F --mime-type -b n.gz i.png d.pdf; F --mime-encoding latin1.txt u16.txt utf8.txt crlf.txt; F --extension i.jpg i.png n.gz; F -z n.gz n.xz n.bz2 a.tgz; F -Z a.tgz
  F -k elf_pie | sed 's/BuildID\[sha1\]=[0-9a-f]*/BuildID/'; F -L link.sh; F -h link.sh; F -s /dev/null; F -e elf -e soft -e tar elf_pie a.tar | sed 's/BuildID\[sha1\]=[0-9a-f]*/BuildID/'; F -b -N -0 s.sh p.py | od -c | head -2
  F -f <(printf 's.sh\ni.png\nnonexistent\n'); F -E nonexistent; echo "E rc=$?"; F -P bytes=64 elf_pie | cut -c1-40; F --apple d.pdf; F -r latin1.txt; F --version | head -1; }
sc_custom_magic() { F -m my.magic t.bce s.sh; F -m my.magic -i t.bce; F -m my.magic --extension t.bce; x file -C -m my.magic; ls my.magic*; F -m my.magic.mgc t.bce; F -m my.magic:/usr/share/misc/magic.mgc t.bce i.png
  F -c -m my.magic | head -4; F -l 2>/dev/null | wc -l; F -m /nonexistent/magic s.sh 2>&1 | head -1; }
