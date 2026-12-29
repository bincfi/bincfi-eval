# SPDX-License-Identifier: BSD-2-Clause
# cover/sed.sh -- GNU sed 4.9. Not in binCFI's suite. Extended and basic regex, multibyte (UTF-8) matching, the
# hold space and branching, in-place editing with backups, w/r/R files, the e command and s///e (followed
# children), -z/-s/-u, case conversion, line wrapping (l), address steps and ranges, Q/q exit codes, --debug.
CV_PROGS=(/usr/bin/sed)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/date /usr/bin/echo /usr/bin/printf)

cv_setup() { seq 1 20000 | awk '{print "line " $1 " " ($1 % 7) " item" ($1 * 31 % 97)}' > big.txt; printf 'one\ntwo\nthree\nfour\nfive\nsix\n' > s.txt
             printf 'café naïve\nΣίσυφος Ωμέγα\n日本語のテキスト\nmixed ÀÉÎ text\n' > u.txt; printf 'a\0b\0c\0' > z.bin; printf 'INSERTED\n' > ins.txt; }
S() { x sed "$@"; local rc=$?; [ $rc = 0 ] || echo "[sed rc=$rc]"; }

sc_regex_big() { S -n -E 's/^line ([0-9]+) 3 item(4[0-9])$/\2:\1/p' big.txt | md5sum; S -n '/item\(1\|2\)\{1,\}5\b/=' big.txt | tail -3
  S -E 's/([0-9])([0-9])/\2\1/g; s/(item)([0-9]+)/\U\1\E-\2/' big.txt | sed -n '100,103p'; S -n '/^line 1999[0-9]/,+2p' big.txt; S -n '0~2500p' big.txt; S '5000,$d; 1,4990d' big.txt
  S -E ':a; s/^([^0-9]*[0-9]+)([0-9]{3})/\1,\2/; ta' <<< "1234567890 x 987654"; S -n '$=' big.txt; S -n '/line 100\b/{n;n;p;q}' big.txt; S 's/[[:digit:]]\{4,\}/<&>/2' big.txt | sed -n '12345p'; }
sc_hold_branch() { S -n '1!G;h;$p' s.txt; S -n '$!{h;d};x;G;p' s.txt; S '$!N;s/\n/ + /' s.txt; S -n '/two/,/four/{/four/!{H;d}};${x;s/\n/,/g;p}' s.txt
  S ':x; N; $!bx; s/\n/|/g' s.txt; S -n '/t/{s/t/T/;:y;s/e/E/;ty;p}' s.txt; S 'n;d' s.txt; S '2q5' s.txt; echo "q rc=$?"; S '3Q7' s.txt; echo "Q rc=$?"; S '=' s.txt | S 'N;s/\n/ /'; }
sc_files_inplace() { cp s.txt e.txt; S -i.bak 's/o/0/g; 2i\
inserted line
4a appended
$c\
changed last' e.txt; cat e.txt e.txt.bak; S -n -e '/o/w w_o.txt' -e '/e/w /dev/stdout' s.txt; cat w_o.txt; S '2r ins.txt' s.txt; S 'R ins.txt' s.txt | head -4
  S -s -n '$p' s.txt big.txt; S -n 'F;=' s.txt | head -4; cp s.txt f2.txt; S -i -E 's/(.*)/[\1]/' s.txt f2.txt; cat f2.txt; S --follow-symlinks -n 1p s.txt; S -i '1d' nonexistent.txt 2>&1; }
sc_exec_e() { S '2e echo executed-before' s.txt | head -4; S -E 's/^(f.*)$/echo "\1" | tr a-z A-Z/e' s.txt; S -n '1{s/.*/printf "%s-%s\\n" via e/e;p}' s.txt; S '3e true' s.txt | wc -l; }
sc_unicode_z_misc() { S 's/./[&]/3' u.txt; S -E 's/[[:upper:]]+/<&>/g' u.txt; S 'y/abcé/ABCÉ/' u.txt; S -n 'l 20' u.txt; S 's/\w\+/W/g' u.txt; LC_ALL=C S 's/./X/g' u.txt | head -2
  S -z 's/\x00/|/g; s/b/B/' z.bin | od -c | head -2; S -u 's/x/y/' s.txt | head -2; S --debug -n '1{s/one/1/;p}' s.txt; S -E 's/(a|e)\1/DOUBLE/g;s/\bt\B/T/g' s.txt
  S 's/one/\x41\o102\d67\n\t|/' s.txt | head -2; S --posix 's/o\+/O/' s.txt | head -2; S -n '/\cONE/p' s.txt 2>&1; S 's/(/x/' s.txt 2>&1; S --version | head -1; S --help | wc -l; }
