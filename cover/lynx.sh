# SPDX-License-Identifier: BSD-2-Clause
# cover/lynx.sh -- lynx 2.9 (GnuTLS, zlib, ncurses). binCFI's tests/apps has 3 steps (-dump of a local page and of
# a served page, -source); these reach the rest: charset tables, HTTP features (redirects, cookies, auth, gzip,
# chunked, POST/GET data, HEAD), TLS, crawling, directory listings, config files, option variants, and the
# curses UI driven by a keystroke script on a pseudo-terminal.
CV_PROGS=(/usr/bin/lynx)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash)      # lynx runs mailcap tests and helpers through sh (followed protected)
CV_NEEDS=(http)

cv_setup() {
  cat > local.html <<'EOF'
<html><head><title>Local &amp; complex</title><base href="http://example.invalid/base/">
<meta http-equiv="refresh" content="5; url=http://example.invalid/next"></head><body>
<h1>Frames, maps, nesting</h1>
<frameset cols="50%,50%"><frame src="left.html" name="left"><frame src="right.html" name="right"></frameset>
<iframe src="inner.html" title="inner frame"></iframe>
<map name="m"><area shape="rect" coords="0,0,10,10" href="/area1" alt="area one"><area shape="circle" coords="5,5,5" href="/area2" alt="area two"></map>
<img src="map.png" usemap="#m" alt="image map">
<table><tr><td><table border=1><tr><td>nested a</td><td>nested b</td></tr></table></td><td>outer</td></tr></table>
<p>Ruby: <ruby>漢<rt>kan</rt>字<rt>ji</rt></ruby>. Sub<sub>2</sub> sup<sup>3</sup>. <s>strike</s> <u>under</u> <q>quoted</q>.</p>
<script>document.write("ignored")</script><style>p { color: red }</style><noscript>noscript text</noscript>
<ol type="I" start="4"><li>roman four</li><li>roman five</li></ol><ol type="a"><li>alpha</li><li>beta</li></ol>
<p align="center">centered paragraph</p><p align="right">right aligned</p><hr width="50%">
<address>An address block</address><abbr title="abbreviation">abbr</abbr> <dfn>definition</dfn> <kbd>Ctrl</kbd>
<p>Entities: &nbsp;&ensp;&emsp;&thinsp;&ndash;&mdash;&lsquo;&rsquo;&ldquo;&rdquo;&bull;&hellip;&trade;&reg;&deg;&plusmn;&frac14;&frac12;&frac34;&times;&divide;</p>
<p>Numeric: &#169; &#xA9; &#8482; &#x1D11E; &#65533; &#128512;</p>
</body></html>
EOF
  printf '<html><body><p>caf\xe9 \x93smart quotes\x94 \x80uro \x85</p></body></html>\n' > cp1252.html
  printf 'plain text file\n<b>not bold</b>\n\ttab\n' > plain.txt
  mkdir -p tree/sub tree/.hidden; for i in 1 2 3; do echo "file $i" > tree/f$i.txt; done; echo x > tree/sub/deep.html
  ln -s f1.txt tree/link.txt
  cat > lynx.cfg <<'EOF'
INCLUDE:/etc/lynx/lynx.cfg
CHARACTER_SET:iso-8859-1
DEFAULT_KEYPAD_MODE:LINKS_AND_FIELDS_ARE_NUMBERED
LIST_NEWS_NUMBERS:TRUE
JUSTIFY:TRUE
COLLAPSE_BR_TAGS:FALSE
MAKE_LINKS_FOR_ALL_IMAGES:TRUE
STARTFILE:about:blank
EOF
  printf 'PERSISTENT_COOKIES:TRUE\nACCEPT_ALL_COOKIES:TRUE\n' > cookies.cfg
  printf 'q=posted+data&n=%%C3%%A9&empty=\n---\n' > post.dat
}

sc_dump_width_nolist() { x lynx -dump -width=50 -nolist "$CV_HTTP/"; }
sc_dump_numbered()     { x lynx -dump -number_links -number_fields -width=90 "$CV_HTTP/"; }
sc_listonly()          { x lynx -dump -listonly "$CV_HTTP/"; x lynx -dump -listonly -hiddenlinks=merge -nonumbers "$CV_HTTP/"; }
sc_flags() {   # formatting options on one page
  local f; for f in -justify -underscore -with_backspaces -pseudo_inlines -nomargins -hiddenlinks=ignore -image_links \
                    -minimal -nocolor -noreferer -nounderline -tna -verbose -unique_urls; do
    step "$f"; x lynx -dump "$f" "$CV_HTTP/"; done; }
sc_charsets() {   # charset translation: latin1, Shift_JIS, KOI8-R pages to several display charsets
  local p c; for p in latin1 sjis koi8; do for c in utf-8 iso-8859-1 koi8-r shift_jis us-ascii; do
    step "$p -> $c"; x lynx -dump -display_charset=$c "$CV_HTTP/$p.html"; done; done; }
sc_assume_charset() { x lynx -dump -assume_charset=windows-1252 -display_charset=utf-8 cp1252.html
                      x lynx -dump -assume_local_charset=iso-8859-1 -display_charset=utf-8 cp1252.html
                      x lynx -dump -display_charset=us-ascii local.html; }
sc_local_complex()  { x lynx -dump -width=80 local.html; x lynx -dump -force_html plain.txt; x lynx -dump plain.txt
                      x lynx -dump -preparsed local.html; x lynx -source local.html > src.copy; cmp src.copy local.html && echo same; }
sc_head_mime()      { x lynx -head -dump "$CV_HTTP/page2.html"; x lynx -mime_header "$CV_HTTP/plain.txt"; x lynx -head -source "$CV_HTTP/etag"; }
sc_redirects()      { x lynx -dump "$CV_HTTP/redirect?n=3"; x lynx -dump "$CV_HTTP/redirect301"; x lynx -dump "$CV_HTTP/redirect-abs"
                      x lynx -dump "$CV_HTTP/redirect-loop"; echo "loop rc=$?"; x lynx -dump "$CV_HTTP/status/404"; x lynx -dump "$CV_HTTP/status/500"; }
sc_cookies() {      # cookies persisted to a file between invocations
  x lynx -cfg=cookies.cfg -dump -cookie_file=cj -cookie_save_file=cj "$CV_HTTP/cookie/set"
  x lynx -cfg=cookies.cfg -dump -cookie_file=cj -cookie_save_file=cj "$CV_HTTP/cookie/show"
  sed 's/\t[0-9]\{9,\}\t/\tEXPIRES\t/' cj; rm -f cj; }
sc_auth()           { x lynx -dump -auth=user:pa55word "$CV_HTTP/auth/basic"; x lynx -dump -auth=user:wrong "$CV_HTTP/auth/basic" < /dev/null; echo "rc=$?"; }
sc_gzip_chunked()   { x lynx -dump "$CV_HTTP/gzip" | md5sum; x lynx -dump "$CV_HTTP/deflate" | md5sum; x lynx -source "$CV_HTTP/chunked"
                      x lynx -source "$CV_HTTP/textbig.txt" | sha256sum; x lynx -source "$CV_HTTP/big" | sha256sum; }
sc_post_get_data()  { x lynx -dump -post_data "$CV_HTTP/echo" < post.dat; x lynx -dump -get_data "$CV_HTTP/echo" < post.dat
                      x lynx -source -useragent="bce-agent/1" -dump "$CV_HTTP/headers"; }
sc_https()          { SSL_CERT_FILE=$CV_FX/ca.crt x lynx -dump "$CV_HTTPS/page2.html"; SSL_CERT_FILE=$CV_FX/ca.crt x lynx -source "$CV_HTTPS/gzip" | md5sum
                      SSL_CERT_FILE=$CV_FX/ca.crt x lynx -dump -listonly "$CV_HTTPS/"; }
sc_crawl() {        # -crawl -traversal (needs a terminal) writes lnk*.dat, traverse.dat, traverse2.dat in the current directory
  mkdir c && cd c && xpty lynx -crawl -traversal -realm -term=vt100 "$CV_HTTP/crawl/a.html"; echo "rc=$?"; ls; for f in *; do echo "== $f"; sort "$f"; done; }
sc_crawl_dump()     { x lynx -crawl -dump "$CV_HTTP/crawl/a.html"; }
sc_local_dir()      { x lynx -dump "file://localhost$PWD/tree/" | sed "s#$PWD#WORK#g"; x lynx -dump tree/sub/deep.html; }
sc_stdin()          { printf '<html><body><h2>from stdin</h2><a href="/x">x</a></body></html>' | x lynx -dump -stdin
                      x lynx -dump -stdin -force_html < plain.txt; }
sc_cfg_lss()        { x lynx -cfg=lynx.cfg -dump -width=70 "$CV_HTTP/latin1.html"; x lynx -cfg=lynx.cfg -dump "$CV_HTTP/"; x lynx -show_cfg -cfg=lynx.cfg | grep -c .; }
sc_help_version()   { x lynx -version | head -3; x lynx -help 2>&1 | wc -l; x lynx -dump lynxcgi:/bin/true; x lynx -dump about:blank; }
sc_curses_save() {  # the full-screen UI on a pty: follow a link, then print the page to a file, then quit
  local k; { echo "key Down Arrow"; echo "key Right Arrow"; echo "key p"; echo "key ^J"; echo "key ^U"
             for k in s a v e d . t x t; do echo "key $k"; done; echo "key ^J"; echo "key q"; echo "key y"; } > keys
  xpty lynx -cmd_script=keys -term=vt100 -nopause "$CV_HTTP/page2.html"; echo "rc=$?"; cat saved.txt; rm -f keys; }
sc_curses_goto() {   # G)o to a typed URL, save it, toggle the source view (\), save again, quit
  _keys() { local i; for ((i = 0; i < ${#1}; i++)); do echo "key ${1:i:1}"; done; }
  { echo "key g"; echo "key ^U"; _keys "$CV_HTTP/latin1.html"; echo "key ^J"; echo "key p"; echo "key ^J"; echo "key ^U"; _keys l1.txt
    echo "key ^J"; echo 'key \'; echo "key p"; echo "key ^J"; echo "key ^U"; _keys src.txt; echo "key ^J"; echo "key q"; echo "key y"; } > keys
  xpty lynx -cmd_script=keys -term=vt100 -nopause -display_charset=utf-8 "$CV_HTTP/page2.html"; echo "rc=$?"; cat l1.txt src.txt; rm -f keys; }
