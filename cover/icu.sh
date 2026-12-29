# SPDX-License-Identifier: BSD-2-Clause
# cover/icu.sh -- ICU 74 tools (libicuuc, libicui18n, libicutu, libicudata). binCFI's tests/apps has a UTF-16
# conversion, Any-Latin, a substitution callback, and genrb/derb of one bundle. Here: stateful and multibyte
# converters, many transliterator chains (compound IDs, rules files, inverse, filters), every callback, and
# the data builders: genrb/derb on a bundle with all resource types, genbrk (break rules), gendict, gennorm2,
# makeconv (a converter from a .ucm), icupkg, icuinfo.
CV_PROGS=(/usr/bin/uconv /usr/bin/genrb /usr/bin/derb /usr/bin/genbrk /usr/bin/gendict /usr/sbin/gennorm2 /usr/bin/makeconv /usr/sbin/icupkg /usr/bin/icuinfo)
cv_setup() { printf 'Hello, Wörld! Ελληνικά Русский 日本語 中文 한국어 العربية हिन्दी ﬁ ① ½ “quotes” 😀\n' > u.txt; seq 1 5000 | sed 's/$/ naïve café/' > big.txt
  printf '!!chain;\n$L = [:L:];\n$D = [:Nd:];\n$L+ {200};\n$D+ {100};\n.;\n' > rules.txt; printf 'apple\nbanana\ncherry\ndate\nelderberry\n' > words.txt
  printf '# test\n00C5=0041 030A\n212B>00C5\n0300:230\n030A:230\n00E9=0065 0301\n0301:230\n' > norm.txt
  { printf '<code_set_name>     "bce-test"\n<mb_cur_max>        1\n<mb_cur_min>        1\n<uconv_class>       "SBCS"\n<subchar>           \\x3F\nCHARMAP\n'
    for i in $(seq 0 127); do printf '<U%04X> \\x%02X |0\n' $i $i; done; printf '<U00E9> \\xE9 |0\n<U20AC> \\x80 |0\nEND CHARMAP\n'; } > bce.ucm
  cat > root.txt <<'EOF'
root {
  hello { "Hello" }
  greeting { "Grüße, 世界" }
  arr { "a", "b", "c" }
  n:int { 42 }
  neg:int { -7 }
  iv:intvector { 1, 2, 3, 65535 }
  bin:bin { deadbeef00ff }
  nested { level1 { level2 { "deep" } } }
  tbl { b { "2" } a { "1" } c { "3" } }
  esc { "tab\tnewline\nunicode\u263A" }
}
EOF
  printf 'de {\n  hello { "Hallo" }\n  extra { "nur deutsch" }\n}\n' > de.txt; printf '$vowel = [aeiou];\n$vowel } x > X;\nab > AB;\n:: Upper ();\n' > tr.txt; }
U() { x uconv "$@"; local rc=$?; [ $rc = 0 ] || echo "[uconv rc=$rc]"; }
sc_converters() { local c; for c in utf-16 utf-16be utf-32 utf-7 scsu bocu-1 cesu-8 gb18030 euc-jp shift_jis iso-2022-jp iso-2022-kr iso-2022-cn hz-gb-2312 big5-hkscs ibm-1047 ibm-37 windows-1252 iso-8859-7 koi8-r x11-compound-text iscii-dev lmbcs-1 utf-16,version=1; do
    U -f utf-8 -t "$c" --to-callback substitute u.txt > o.bin; printf '%-18s %4d %s ' "$c" $(wc -c < o.bin) $(sha256sum < o.bin | cut -c1-12); U -f "$c" -t utf-8 o.bin | md5sum | cut -c1-12; done; rm -f o.bin
  U -f utf-8 -t utf-16 big.txt | U -f utf-16 -t gb18030 | U -f gb18030 -t utf-8 | cmp - big.txt && echo chain-ok; U -l | wc -l; U --list-code windows-1252 | head -2; U --default-code | grep -c .; }
sc_callbacks() { local cb; for cb in substitute skip stop escape escape-icu escape-java escape-c escape-xml escape-xml-hex escape-xml-dec escape-unicode escape-css2; do
    printf '%-16s ' $cb; U -f utf-8 -t us-ascii --to-callback $cb u.txt | head -c 120; echo; done
  printf 'bad \xff\xfe \xc3 bytes\n' > bad.txt; for cb in substitute skip stop escape escape-icu; do printf '%-12s ' $cb; U -f utf-8 -t utf-8 --from-callback $cb bad.txt | od -c | head -1 | cut -c8-70; done
  U -f utf-8 -t iso-8859-1 -c u.txt | head -c 60; echo; U -f utf-8 -t us-ascii -i u.txt | head -c 40; echo; U --fallback -f utf-8 -t windows-1252 u.txt | od -c | head -2 | tail -1; }
sc_transliterators() { local t; for t in Any-Latin Latin-ASCII 'Any-Latin; Latin-ASCII' NFD NFKC Any-Upper Any-Title Any-Hex Hex-Any Any-Name Han-Latin/Names Greek-Latin/UNGEGN Cyrillic-Latin Katakana-Hiragana Fullwidth-Halfwidth Any-Publishing Latin-Greek Any-Accents '[:Latin:] Upper' 'Any-Latin; NFD; [:Nonspacing Mark:] Remove; NFC' Arabic-Latin Devanagari-Latin Hangul-Latin; do
    printf '%-30s ' "$t"; U -f utf-8 -t utf-8 -x "$t" u.txt | head -c 160; echo; done
  U -f utf-8 -t utf-8 -x 'Any-Hex; Hex-Any' u.txt | cmp - u.txt && echo hex-roundtrip; U -f utf-8 -t utf-8 -x "$(cat tr.txt)" <<< 'about axe box' ; U -f utf-8 -t utf-8 -x 'Latin-Cyrillic' <<< 'shchuka zhuk'; U -L | tr ' ' '\n' | wc -l; }
sc_data_builders() { R() { x "$@"; local rc=$?; [ $rc = 0 ] || echo "[${1##*/} rc=$rc]"; }
  mkdir out cv ex; R genrb -d out root.txt de.txt; ls out; R derb -c out/root.res 2>&1 | head -30; R derb -c out/de.res 2>&1; R derb -c -A out/root.res 2>&1 | grep -c .; R genrb -d out --formatVersion 1 -k root.txt; R genrb -d out -R root.txt; ls out | wc -l
  R genbrk -r rules.txt -o b.brk; wc -c < b.brk; R gendict --uchars words.txt w.dict 2>&1 | grep -v -E '^gendict: done' ; wc -c < w.dict; R gendict --bytes --transform offset-0x0 words.txt wb.dict 2>&1 | tail -1
  R gennorm2 -o n.nrm norm.txt; wc -c < n.nrm; R gennorm2 --fast -o nf.nrm norm.txt; wc -c < nf.nrm; R makeconv -d cv bce.ucm 2>&1; ls cv; R makeconv -v bce.ucm 2>&1 | grep -c .
  echo root.res > list.txt; R icupkg -a list.txt -s out new pkg.dat; R icupkg -l pkg.dat; R icupkg -tb pkg.dat pkgb.dat; R icupkg -l pkgb.dat; R icupkg -x root.res -d ex pkg.dat; ls ex 2>/dev/null
  R icuinfo | grep -E 'version|platform\.' | head -5; R icuinfo -L 2>&1 | head -2; R genrb nonexistent.txt 2>&1 | head -1; printf 'root { broken \n' > bad.txt; R genrb -d out bad.txt 2>&1 | head -2; }
