# SPDX-License-Identifier: BSD-2-Clause
# cover/iconv.sh -- glibc iconv(1): every conversion loads a gconv module with dlopen (gconv manifest). Not in
# binCFI's suite. Single-byte, multibyte and stateful charsets (EUC, Shift_JIS, GB18030, BIG5-HKSCS,
# ISO-2022-JP/KR/CN, UTF-7, EBCDIC, UTF-16/32 with BOMs), //TRANSLIT, //IGNORE, -c, invalid input.
CV_PROGS=(/usr/bin/iconv)
CV_MANIFESTS=(gconv)
cv_setup() { printf 'ASCII text, café naïve résumé, Ελληνικά, Русский, 日本語テキスト, 中文简体, 한국어, עברית, العربية, emoji 😀 €£¥ ½ ©\n' > u.txt
             printf 'only latin: café crème brûlée ÀÉÎÕÜ ß\n' > l.txt; printf 'bad \xff\xfe bytes \xc3 here\n' > bad.txt; seq 1 20000 | sed 's/$/ naïve/' > big.txt; }
I() { x iconv "$@"; local rc=$?; [ $rc = 0 ] || echo "[iconv rc=$rc]"; }
sc_multibyte_stateful() { local c; for c in UTF-16 UTF-16LE UTF-16BE UTF-32 UTF-32BE UTF-7 UCS-2 GB18030 EUC-JP SHIFT_JIS CP932 EUC-KR CP949 BIG5-HKSCS EUC-TW ISO-2022-JP ISO-2022-JP-3 ISO-2022-KR ISO-2022-CN-EXT GBK UTF-7-IMAP; do
    I -f UTF-8 -t $c//TRANSLIT u.txt > o.bin; printf '%-15s %4d %s ' $c $(wc -c < o.bin) $(sha256sum < o.bin | cut -c1-12); I -f $c -t UTF-8 o.bin | md5sum | cut -c1-12; done; rm -f o.bin; }
sc_single_byte() { local c; for c in ISO-8859-1 ISO-8859-15 CP1252 CP850 CP437 MACINTOSH KOI8-R CP1251 ISO-8859-7 CP1253 IBM037 IBM1047 EBCDIC-US HP-ROMAN8 ARMSCII-8 TIS-620 VISCII GEORGIAN-PS CP1255 ISO-8859-6; do
    printf '%-12s ' $c; I -f UTF-8 -t $c//TRANSLIT l.txt | od -An -tx1 | tr -d ' \n' | cut -c1-48; done
  I -f UTF-8 -t ASCII//TRANSLIT u.txt; I -f UTF-8 -t ISO-8859-1//TRANSLIT u.txt | I -f ISO-8859-1 -t UTF-8; I -f IBM037 -t UTF-8 <(iconv -f UTF-8 -t IBM037 l.txt); }
sc_errors_options() { I -f UTF-8 -t ASCII bad.txt; I -c -f UTF-8 -t ASCII bad.txt; I -f UTF-8 -t UTF-16//IGNORE bad.txt | wc -c; I -f UTF-8 -t ISO-8859-1 u.txt | wc -c; I -f NOPE -t UTF-8 l.txt; I -l | wc -l
  I -f UTF-8 -t UTF-16 big.txt | I -f UTF-16 -t GB18030 | I -f GB18030 -t UTF-8 | cmp - big.txt && echo chain-ok; I -f UTF-8 -t ASCII//TRANSLIT//IGNORE u.txt 2>&1 | head -1; I --from-code=latin1 --to-code=utf8 -o out.txt l.txt; md5sum out.txt; }
