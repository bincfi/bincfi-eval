# SPDX-License-Identifier: BSD-2-Clause
# cover/curl.sh -- curl 8.5 (OpenSSL, nghttp2, libssh, libidn2, brotli, zstd, GSSAPI). binCFI's tests/apps has
# two steps (a GET and a 404); these reach methods and bodies, multipart, cookies, redirects, auth, content
# encodings, ranges, globbing, the multi interface (--parallel), config files, -w, --libcurl, TLS options, IDN.
CV_PROGS=(/usr/bin/curl)
CV_NEEDS=(http)

cv_setup() {
  head -c 70000 /dev/zero | tr '\0' 'a' > up.txt; printf 'binary\0data\1\2\3' > up.bin
  printf 'url = "%s/headers"\nheader = "X-Test: from-config"\nsilent\nshow-error\n' "$CV_HTTP" > curl.cfg
  printf 'machine 127.0.0.1 login user password pa55word\n' > netrc
  printf '%s/page2.html\n%s/plain.txt\n%s/json\n' "$CV_HTTP" "$CV_HTTP" "$CV_HTTP" > urls.txt
}
H() { x curl -sS "$@"; echo " [rc=$?]"; }     # one request; curl's exit code shown in stdout too

sc_get_head_info()  { H -i "$CV_HTTP/page2.html"; H -I "$CV_HTTP/page2.html"; H -o /dev/null -w '%{http_code} %{size_download} %{content_type} %{num_headers}\n' "$CV_HTTP/"
                      H "$CV_HTTP/status/404" -w '%{http_code}\n'; H --fail "$CV_HTTP/status/404"; H --fail-with-body "$CV_HTTP/status/500"; }
sc_methods_bodies() { H -X PUT --data-binary @up.bin "$CV_HTTP/echo"; H -X DELETE "$CV_HTTP/echo?x=1"; H -d a=1 -d b=two "$CV_HTTP/echo"
                      H --data-urlencode "q=a b&c=é" --data-urlencode name@up.bin "$CV_HTTP/echo"; H -G -d k=v -d k2=v2 "$CV_HTTP/echo"
                      H --json '{"j":[1,2]}' "$CV_HTTP/echo"; H -T up.txt "$CV_HTTP/echo"; H -H "Transfer-Encoding: chunked" -d @up.txt "$CV_HTTP/echo"; }
sc_multipart()      { H -F field=value -F "file=@up.bin;type=application/x-test" -F "txt=<up.txt" -F "name=@up.txt;filename=renamed.txt" "$CV_HTTP/echo" | grep -v -E 'body_sha256|boundary='; }   # the boundary is random
sc_headers_ua()     { H -H "X-Test: one" -H "Accept-Language: de" -A "bce-agent/2" -e "$CV_HTTP/ref" "$CV_HTTP/headers"; H -K curl.cfg; }
sc_redirects()      { H -L "$CV_HTTP/redirect?n=4" -w '%{num_redirects} %{url_effective}\n'; H -L --max-redirs 2 "$CV_HTTP/redirect?n=4"
                      H -L "$CV_HTTP/redirect-loop" --max-redirs 5; H -L -d x=y "$CV_HTTP/redirect-post" -w '%{http_code}\n'; H "$CV_HTTP/redirect301" -w '%{redirect_url}\n'; }
sc_cookies()        { H -c jar -o /dev/null "$CV_HTTP/cookie/set"; sed 's/\t[0-9]\{9,\}\t/\tEXP\t/' jar | grep -v '^#'; H -b jar "$CV_HTTP/cookie/show"
                      H -b "a=1; b=2" "$CV_HTTP/cookie/show"; H -L -b /dev/null "$CV_HTTP/cookie/set"; rm -f jar; }
sc_auth()           { H -u user:pa55word "$CV_HTTP/auth/basic"; H -u user:bad "$CV_HTTP/auth/basic" -w '%{http_code}\n'; H --netrc-file netrc "$CV_HTTP/auth/basic"
                      H --anyauth -u user:pa55word "$CV_HTTP/auth/basic"; }
sc_encodings()      { H --compressed "$CV_HTTP/gzip" | md5sum; H --compressed "$CV_HTTP/deflate" | md5sum; H -H "Accept-Encoding: gzip" "$CV_HTTP/gzip" | md5sum
                      H "$CV_HTTP/chunked" | md5sum; H --raw "$CV_HTTP/chunked" | md5sum; H --tr-encoding "$CV_HTTP/plain.txt"; }
sc_ranges_resume()  { H -r 0-99 "$CV_HTTP/big" | md5sum; H -r 1000- "$CV_HTTP/textbig.txt" | md5sum; H -o part.bin -r 0-500000 "$CV_HTTP/big"
                      H -C - -o part.bin "$CV_HTTP/big"; sha256sum part.bin; H --etag-save et "$CV_HTTP/etag"; H --etag-compare et "$CV_HTTP/etag" -w '%{http_code}\n'
                      H -z "Thu, 01 Jan 2026 00:00:00 GMT" "$CV_HTTP/etag" -w '%{http_code}\n'; rm -f part.bin; }
sc_glob_output()    { H "$CV_HTTP/crawl/[a-e].html" -o "c_#1.html" --create-dirs; H "$CV_HTTP/dir/file{1,7,30}.txt" -o "d/#1" --create-dirs; ls -R c_* d
                      H -O --output-dir od --create-dirs "$CV_HTTP/plain.txt"; H --remote-name-all --output-dir od "$CV_HTTP/json" "$CV_HTTP/page2.html"; ls od; }
sc_parallel()       { H -Z --parallel-max 4 "$CV_HTTP/slow" -o s1 "$CV_HTTP/slow" -o s2 "$CV_HTTP/big" -o s3 "$CV_HTTP/textbig.txt" -o s4 "$CV_HTTP/gzip" -o s5 --compressed
                      sha256sum s1 s2 s3 s4 s5; H --config <(sed 's/^/url = /' urls.txt) -o /dev/null -w '%{url_effective} %{http_code}\n'; rm -f s?; }
sc_writeout_vars()  { H -o /dev/null -w '%{method} %{scheme} %{http_version} %{response_code} %{size_header} %{content_type} %{header{content-length}} %{exitcode}\n' "$CV_HTTP/json"
                      H --variable "%HOME" --variable host=127.0.0.1 --expand-url "http://{{host}}:$CV_HTTP_PORT/echo?h={{host:url}}"; }
sc_libcurl_trace()  { H --libcurl gen.c -o /dev/null "$CV_HTTP/plain.txt"; grep -E 'curl_easy_setopt' gen.c | sort; H --trace-ascii tr.txt -o /dev/null "$CV_HTTP/plain.txt"
                      grep -vE '^== Info: (  Trying|Connected|.*left intact)' tr.txt | sed "s/$CV_HTTP_PORT/PORT/g" | grep -c .; rm -f tr.txt; }
sc_https()          { H --cacert "$CV_FX/ca.crt" "$CV_HTTPS/page2.html"; H --cacert "$CV_FX/ca.crt" --tlsv1.2 --tls-max 1.2 "$CV_HTTPS/json" -w ' %{ssl_verify_result}\n'
                      H --cacert "$CV_FX/ca.crt" --tls13-ciphers TLS_CHACHA20_POLY1305_SHA256 "$CV_HTTPS/gzip" --compressed | md5sum
                      H --cacert "$CV_FX/ca.crt" --tlsv1.2 --tls-max 1.2 --ciphers ECDHE-RSA-AES128-GCM-SHA256 "$CV_HTTPS/big" | sha256sum
                      H "$CV_HTTPS/page2.html" -w '%{http_code}\n'; H -k "$CV_HTTPS/plain.txt"
                      H --cacert "$CV_FX/ca.crt" --pinnedpubkey "sha256//$(openssl x509 -in "$CV_FX/server.crt" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64)" "$CV_HTTPS/plain.txt"
                      H --cacert "$CV_FX/ca.crt" --pinnedpubkey "sha256//AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" "$CV_HTTPS/plain.txt"; }
sc_resolve_idn()    { H --resolve "bce.test:$CV_HTTP_PORT:127.0.0.1" "http://bce.test:$CV_HTTP_PORT/plain.txt"
                      H --resolve "xn--bcher-kva.test:$CV_HTTP_PORT:127.0.0.1" "http://bücher.test:$CV_HTTP_PORT/headers"
                      H --connect-to "foo.test:80:127.0.0.1:$CV_HTTP_PORT" http://foo.test/plain.txt; H "http://127.0.0.1:1/" ; }
sc_file_dict_misc() { H file://$PWD/up.bin | od -c | head -3; H "file://$PWD/nonexistent"; H -V | head -1 | cut -d' ' -f1-2; H --manual | wc -l
                      H -s --url-query "a=b" --url-query "+c=d%20e" --url-query "f=g h" "$CV_HTTP/echo"; H "$CV_HTTP/headers" --proto -all,http; H ftp://127.0.0.1:1/ --proto -ftp; }
sc_retry_fail()     { H --retry 2 --retry-delay 0 --retry-all-errors -o /dev/null -w '%{http_code}\n' "$CV_HTTP/status/503"
                      H --max-filesize 1000 "$CV_HTTP/big" -o /dev/null; H -m 5 "$CV_HTTP/slow"; H --head "$CV_HTTP/nothing"; }
