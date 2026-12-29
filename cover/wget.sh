# SPDX-License-Identifier: BSD-2-Clause
# cover/wget.sh -- GNU wget 1.21 (OpenSSL, PCRE2, zlib, libpsl, libidn2). Not in binCFI's app suite.
# Recursion and link conversion, mirroring, timestamping, continue, cookies, auth, POST/PUT, input lists,
# spider mode, regex accept/reject (PCRE2), HTTPS with a private CA.
CV_PROGS=(/usr/bin/wget)
CV_NEEDS=(http)

cv_setup() {
  printf '%s/page2.html\n%s/plain.txt\n%s/json\n%s/status/404\n' "$CV_HTTP" "$CV_HTTP" "$CV_HTTP" "$CV_HTTP" > urls.txt
  printf 'a=1&b=%%C3%%A9\n' > post.dat
  printf 'header = X-Test: wgetrc\nuser_agent = bce-wget\ntries = 1\n' > wgetrc
}
W() { x wget -q "$@"; echo " [rc=$?]"; }
L() { find "${1:-.}" -type f ! -name urls.txt ! -name post.dat ! -name wgetrc | LC_ALL=C sort | while read -r f; do echo "$(sha256sum < "$f" | cut -c1-16) $f"; done; }

sc_basic()          { W -O - "$CV_HTTP/page2.html"; W -O out.json "$CV_HTTP/json"; W --save-headers -O h.txt "$CV_HTTP/plain.txt"; cat h.txt; W -O - "$CV_HTTP/status/404"; }
sc_recursive()      { W -r -l 3 -np -nH --cut-dirs=0 "$CV_HTTP/crawl/a.html"; L; }
sc_convert_links()  { W -r -l 1 -k -p -E -nH "$CV_HTTP/"; L; grep -o 'href="[^"]*"' index.html | sort | head -30; }
sc_mirror_regex()   { W -m -nH --regex-type=pcre --accept-regex '/dir/file[0-9]\.txt$|/dir/$' "$CV_HTTP/dir/"; L
                      W -r -l 1 -nd -P rej --reject-regex 'file[1-3][0-9]' --regex-type=posix "$CV_HTTP/dir/"; L rej; }
sc_timestamp_cont() { W -N "$CV_HTTP/big"; W -N "$CV_HTTP/big"; sha256sum big; head -c 1000000 big > big.part; mv big.part big2; W -c -O big2 "$CV_HTTP/big"; cmp big big2 && echo cont-ok
                      W -S --spider "$CV_HTTP/big"; W --spider "$CV_HTTP/status/404"; rm -f big big2; }
sc_cookies_auth()   { W --save-cookies cj --keep-session-cookies -O /dev/null "$CV_HTTP/cookie/set"; W --load-cookies cj -O - "$CV_HTTP/cookie/show"
                      sed 's/\t[0-9]\{9,\}\t/\tEXP\t/' cj | grep -v '^#'; rm -f cj
                      W --user=user --password=pa55word -O - "$CV_HTTP/auth/basic"; W --user=user --password=bad -O - "$CV_HTTP/auth/basic"
                      W --auth-no-challenge --http-user=user --http-password=pa55word -O - "$CV_HTTP/auth/basic"; }
sc_post_put()       { W --post-data 'x=1&y=two' -O - "$CV_HTTP/echo"; W --post-file post.dat -O - "$CV_HTTP/echo"
                      W --method=PUT --body-data 'put body' -O - "$CV_HTTP/echo"; W --method=DELETE -O - "$CV_HTTP/echo"
                      W --header 'X-Test: hdr' --header 'Accept-Language: fr' --referer=http://ref.invalid/ -U agent/1 -O - "$CV_HTTP/headers"; }
sc_input_list()     { W -i urls.txt -P in; L in; W -i urls.txt -O - | md5sum; W --config=wgetrc -O - "$CV_HTTP/headers"; }
sc_compress()       { W --compression=gzip -O g.html "$CV_HTTP/gzip"; md5sum g.html; W --compression=none -O n.html "$CV_HTTP/gzip"; md5sum n.html; rm -f g.html n.html; }
sc_redirects()      { W -O - "$CV_HTTP/redirect?n=3"; W --max-redirect=1 -O - "$CV_HTTP/redirect?n=3"; W -O - "$CV_HTTP/redirect-loop"; W --content-on-error -O - "$CV_HTTP/status/500"; }
sc_https()          { W --ca-certificate="$CV_FX/ca.crt" -O - "$CV_HTTPS/page2.html"; W -O - "$CV_HTTPS/page2.html"; W --no-check-certificate -O - "$CV_HTTPS/plain.txt"
                      W --ca-certificate="$CV_FX/ca.crt" --secure-protocol=TLSv1_2 -O - "$CV_HTTPS/big" | sha256sum
                      W --ca-certificate="$CV_FX/ca.crt" -r -l 1 -nH -P tls "$CV_HTTPS/crawl/a.html"; L tls; }
sc_misc()           { W -O - "file:///nonexistent"; W --version | head -1; W --help | wc -l; W -O - --restrict-file-names=windows "$CV_HTTP/plain.txt"
                      W -nv -o log.txt "$CV_HTTP/plain.txt"; sed -E 's/^[0-9-]+ [0-9:]+ //' log.txt; rm -f log.txt plain.txt; W -O - "http://127.0.0.1:1/"; }
