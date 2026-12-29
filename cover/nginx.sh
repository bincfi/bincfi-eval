# SPDX-License-Identifier: BSD-2-Clause
# cover/nginx.sh -- nginx 1.24 (Ubuntu's nginx, with its packaged dynamic modules) as deployed: static files (Range,
# conditional requests, gzip and gzip_static, autoindex, try_files, error pages), TLS 1.2 and 1.3 with session
# resumption and client certificates, HTTP/2, a reverse proxy over two upstreams with keepalive and a response cache,
# rewrites, maps, sub_filter, SSI, basic auth and rate limiting, the dynamic modules (stream TCP proxy, image_filter on
# libgd, xslt on libxml2/libxslt, brotli), and the life cycle: config test, reload with a changed config (HUP), log
# reopening (USR1), graceful stop (QUIT). nginx runs protected (master and workers); curl and openssl are the original
# clients. Configs name ports, so they live in $TMPDIR (not compared); responses are shown as status lines and chosen
# headers, never Date or Server. limit_req applies to content served by a later phase (a file), never to `return`, which
# answers in the rewrite phase, before limit_req's.
CV_PROGS=(/usr/sbin/nginx)
CV_MANIFESTS=("/usr/lib/nginx/modules/*.so")
CV_TIMEOUT=300

cv_setup() {
  mkdir -p html/sub html/new html/app html/img html/xml
  printf '<html><body>index</body></html>\n' > html/index.html
  seq 1 20000 | sed 's/^/line /' > html/big.txt; gzip -9 -n -k html/big.txt
  printf 'sub page\n' > html/sub/page.html; printf 'new place\n' > html/new/doc.html; printf 'try fallback\n' > html/app/fallback.html
  printf 'custom 404 page\n' > html/404.html
  printf '<html><body>before <!--# include virtual="/sub/page.html" --> after; HOST-TOKEN here</body></html>\n' > html/ssi.html
  convert -size 120x80 gradient:red-blue html/img/pic.jpg 2> /dev/null || cv_skip "ImageMagick convert is missing"
  cat > html/xml/doc.xml <<'EOF'
<?xml version="1.0"?>
<items><item n="1">alpha</item><item n="2">beta</item><item n="3">gamma</item></items>
EOF
  cat > html/xml/style.xsl <<'EOF'
<?xml version="1.0"?>
<xsl:stylesheet version="1.0" xmlns:xsl="http://www.w3.org/1999/XSL/Transform">
<xsl:output method="html"/>
<xsl:template match="/"><ul><xsl:for-each select="items/item"><li><xsl:value-of select="@n"/>:<xsl:value-of select="."/></li></xsl:for-each></ul></xsl:template>
</xsl:stylesheet>
EOF
  touch -d '2026-01-02 03:04:05 UTC' html html/* html/*/* 2> /dev/null   # ETag and Last-Modified come from mtime and size
  printf 'alice:%s\n' "$(openssl passwd -apr1 -salt fixedsalt s3cret)" > htpasswd
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 -subj /CN=bce-ca 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj /CN=localhost 2> /dev/null
  printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > srv.ext
  openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -set_serial 1 -out srv.pem -days 3650 -extfile srv.ext 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -keyout cli.key -out cli.csr -subj /CN=client-one 2> /dev/null
  openssl x509 -req -in cli.csr -CA ca.pem -CAkey ca.key -set_serial 2 -out cli.pem -days 3650 2> /dev/null
  rm -f srv.csr cli.csr srv.ext
}
NG=/usr/sbin/nginx
freeport() { local p; while :; do p=$(shuf -i 20000-55000 -n 1); ss -Htan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
ngconf() {   # [main-context lines] < http-context body -> $TMPDIR/ng/nginx.conf
  local D=$TMPDIR/ng; mkdir -p "$D"/{logs,tmp}
  { printf 'worker_processes 2;\npid %s/nginx.pid;\nerror_log %s/logs/error.log notice;\n%s\n' "$D" "$D" "${1:-}"
    printf 'events { worker_connections 256; }\nhttp {\n  types { text/html html; text/plain txt; image/jpeg jpg; application/xml xml xsl; }\n'
    printf '  default_type application/octet-stream;\n  access_log %s/logs/access.log;\n' "$D"
    printf '  client_body_temp_path %s/tmp/body; proxy_temp_path %s/tmp/proxy; fastcgi_temp_path %s/tmp/fcgi;\n' "$D" "$D" "$D"
    printf '  uwsgi_temp_path %s/tmp/uwsgi; scgi_temp_path %s/tmp/scgi;\n' "$D" "$D"
    sed "s#@HTML@#$PWD/html#g; s#@W@#$PWD#g; s#@T@#$D#g"; printf '}\n'
    [ -n "${NG_STREAM:-}" ] && printf '%s\n' "$NG_STREAM"; } > "$D/nginx.conf"; }
ngstart() { xb $NG -p "$TMPDIR/ng" -c "$TMPDIR/ng/nginx.conf" -e "$TMPDIR/ng/logs/error.log" -g 'daemon off;'; NGPID=$!; cv_wait_port "$1"; }
ngstop() { kill -QUIT "$NGPID" 2> /dev/null; cv_exit "$NGPID" 30; }
h() {   # URL [curl args...] -> status line and chosen headers; the body to $TMPDIR/body
  curl -s -o "$TMPDIR/body" -D - "$@" | tr -d '\r' \
    | grep -iE '^(HTTP/[0-9.]+ [0-9]+|(content-type|content-length|content-encoding|content-range|etag|last-modified|location|accept-ranges|x-[a-z-]+|www-authenticate|vary):)'; }
hs() { curl -s -o /dev/null -w '%{http_code}\n' "$@"; }

sc_static() {
  local P=$CV_PORT
  ngconf <<EOF
  gzip on; gzip_types text/plain; gzip_min_length 100; gzip_vary on; etag on;
  server { listen 127.0.0.1:$P; root @HTML@; error_page 404 /404.html;
    location /big.txt { gzip_static on; }
    location /sub/ { autoindex on; autoindex_exact_size on; }
    location /app/ { try_files \$uri \$uri/ /app/fallback.html; }
  }
EOF
  ngstart $P; local U=http://127.0.0.1:$P
  h $U/; cat "$TMPDIR/body"; h $U/ -I; h $U/big.txt; md5sum < "$TMPDIR/body"
  step "gzip_static and on-the-fly gzip"; h $U/big.txt -H 'Accept-Encoding: gzip'; md5sum < "$TMPDIR/body"; h $U/sub/page.html -H 'Accept-Encoding: gzip'
  step "Range"; h $U/big.txt -r 100-199; cat "$TMPDIR/body"; echo; h $U/big.txt -r 0-9,50-59 | grep -iE '^HTTP|content-type' | sed 's/boundary=.*/boundary=B/'
  step "conditional"; local et; et=$(curl -sI $U/index.html | tr -d '\r' | sed -n 's/^[Ee][Tt]ag: //p')
  hs $U/index.html -H "If-None-Match: $et"; hs $U/index.html -H 'If-Modified-Since: Fri, 02 Jan 2026 03:04:05 GMT'; hs $U/index.html -H 'If-Modified-Since: Thu, 01 Jan 2026 00:00:00 GMT'
  step "autoindex, try_files, 404, 405"; curl -s $U/sub/ | sed -n 's/^<a href="\([^"]*\)">.*/\1/p'
  curl -s $U/app/missing; h $U/nothing; cat "$TMPDIR/body"; hs -X DELETE $U/index.html
  ngstop; }
sc_tls_h2() {
  local P=$CV_PORT S=$CV_PORT2
  ngconf <<EOF
  ssl_certificate @W@/srv.pem; ssl_certificate_key @W@/srv.key; ssl_protocols TLSv1.2 TLSv1.3;
  ssl_session_cache shared:S:1m; ssl_session_tickets off; ssl_client_certificate @W@/ca.pem; ssl_verify_client optional;
  server { listen 127.0.0.1:$S ssl http2; root @HTML@;
    location /who { return 200 "verify=\$ssl_client_verify dn=\$ssl_client_s_dn proto=\$ssl_protocol h=\$server_protocol\n"; } }
  server { listen 127.0.0.1:$P; return 301 https://localhost:$S\$request_uri; }
EOF
  ngstart $S; local U=https://localhost:$S R=(--resolve "localhost:$S:127.0.0.1" --cacert ca.pem)
  curl -s "${R[@]}" $U/who; curl -s "${R[@]}" --http1.1 $U/who; curl -s "${R[@]}" --tlsv1.2 --tls-max 1.2 $U/who
  curl -s "${R[@]}" --cert cli.pem --key cli.key $U/who; curl -s "${R[@]}" -o /dev/null -w '%{http_version} %{http_code}\n' $U/big.txt
  step "redirect from plain HTTP"; curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' http://127.0.0.1:$P/x | sed "s/:$S/:TLSPORT/"
  step "session resumption (TLS 1.2, server cache)"
  echo | openssl s_client -connect 127.0.0.1:$S -tls1_2 -CAfile ca.pem -sess_out "$TMPDIR/sess" 2> /dev/null | grep -oE '^(New|Reused), TLSv1\.[0-9]'
  echo | openssl s_client -connect 127.0.0.1:$S -tls1_2 -CAfile ca.pem -sess_in "$TMPDIR/sess" 2> /dev/null | grep -oE '^(New|Reused), TLSv1\.[0-9]'
  ngstop; }
sc_proxy_cache() {
  local P=$CV_PORT B1 B2; B1=$(freeport); B2=$(freeport)
  ngconf 'worker_processes 1;' <<EOF
  proxy_cache_path @T@/cache levels=1:2 keys_zone=c:1m max_size=10m;
  upstream back { server 127.0.0.1:$B1; server 127.0.0.1:$B2; keepalive 8; }
  server { listen 127.0.0.1:$B1; location / { add_header X-Backend one; return 200 "one \$request_uri \$http_x_forwarded_for \$http_x_tag\n"; } }
  server { listen 127.0.0.1:$B2; location / { add_header X-Backend two; return 200 "two \$request_uri \$http_x_forwarded_for \$http_x_tag\n"; } }
  server { listen 127.0.0.1:$P;
    location /api/ { proxy_pass http://back; proxy_http_version 1.1; proxy_set_header Connection ""; proxy_set_header X-Forwarded-For 10.9.8.7;
                     proxy_set_header X-Tag t-\$arg_t; add_header X-Up \$upstream_status; }
    location /cached/ { proxy_pass http://back; proxy_cache c; proxy_cache_valid 200 10m; add_header X-Cache \$upstream_cache_status; }
    location /hdr { proxy_pass http://back; proxy_hide_header X-Backend; add_header X-Rewritten yes; }
  }
EOF
  sed -i 's/^worker_processes 2;$//' "$TMPDIR/ng/nginx.conf"   # one worker: the round robin is then a fixed sequence
  ngstart $P; cv_wait_port $B1; cv_wait_port $B2; local U=http://127.0.0.1:$P i
  for i in 1 2 3 4; do curl -s "$U/api/r$i?t=$i"; done
  step "cache"; for i in 1 2 3; do h $U/cached/page | grep -iE '^x-cache'; cat "$TMPDIR/body"; done
  find "$TMPDIR/ng/cache" -type f | wc -l
  step "header rewriting"; h $U/hdr; cat "$TMPDIR/body"
  ngstop; }
sc_rewrite_auth() {
  local P=$CV_PORT
  ngconf <<EOF
  map \$http_x_tier \$tier { default basic; gold premium; ~^plat platinum; }
  limit_req_zone \$binary_remote_addr zone=one:1m rate=1r/m;
  server { listen 127.0.0.1:$P; root @HTML@; ssi on;
    rewrite ^/old/(.*)\$ /new/\$1 permanent;
    location = /moved { return 302 /new/doc.html; }
    location = /tier { return 200 "tier=\$tier\n"; }
    location = /ssi.html { sub_filter HOST-TOKEN "replaced-token"; sub_filter_once off; }
    location /private/ { auth_basic "bce"; auth_basic_user_file @W@/htpasswd; alias @HTML@/sub/; }
    location = /limited { limit_req zone=one burst=2 nodelay; limit_req_status 503; try_files /sub/page.html =404; }   # not return: it runs before limit_req
  }
EOF
  ngstart $P; local U=http://127.0.0.1:$P i
  h $U/old/doc.html | sed "s/:$P/:PORT/"; h $U/moved | sed "s/:$P/:PORT/"; curl -sL $U/old/doc.html
  curl -s $U/tier; curl -s -H 'X-Tier: gold' $U/tier; curl -s -H 'X-Tier: platinum-x' $U/tier
  curl -s $U/ssi.html
  step "basic auth"; hs $U/private/page.html; hs -u alice:wrong $U/private/page.html; curl -s -u alice:s3cret $U/private/page.html
  step "limit_req: burst 2, nodelay"; for i in 1 2 3 4 5 6; do hs $U/limited; done
  grep -c 'limiting requests' "$TMPDIR/ng/logs/error.log"
  ngstop; }
sc_modules() {
  local P=$CV_PORT S=$CV_PORT2 M=/usr/lib/nginx/modules
  NG_STREAM="stream { upstream web { server 127.0.0.1:$P; } server { listen 127.0.0.1:$S; proxy_pass web; } }" \
  ngconf "load_module $M/ngx_stream_module.so; load_module $M/ngx_http_image_filter_module.so; load_module $M/ngx_http_xslt_filter_module.so;
load_module $M/ngx_http_brotli_filter_module.so; load_module $M/ngx_http_brotli_static_module.so;" <<EOF
  brotli on; brotli_types text/plain; brotli_min_length 100;
  server { listen 127.0.0.1:$P; root @HTML@;
    location /img/ { image_filter resize 60 40; image_filter_jpeg_quality 80; }
    location = /rot.jpg { alias @HTML@/img/pic.jpg; image_filter rotate 90; }
    location /xml/ { xslt_stylesheet @HTML@/xml/style.xsl; xslt_types application/xml; }
  }
EOF
  ngstart $P; cv_wait_port $S; local U=http://127.0.0.1:$P
  step "stream: TCP proxy to the http server"; curl -s http://127.0.0.1:$S/index.html
  step "image_filter"; curl -s $U/img/pic.jpg -o "$TMPDIR/small.jpg"; identify -format '%m %wx%h\n' "$TMPDIR/small.jpg"
  curl -s $U/rot.jpg -o "$TMPDIR/rot.jpg"; identify -format '%m %wx%h\n' "$TMPDIR/rot.jpg"
  step "xslt"; curl -s $U/xml/doc.xml
  step "brotli"; h $U/big.txt -H 'Accept-Encoding: br'; curl -s --compressed -H 'Accept-Encoding: br' $U/big.txt | md5sum
  ngstop; }
sc_lifecycle() {
  local P=$CV_PORT
  ngconf <<EOF
  server { listen 127.0.0.1:$P; location / { return 200 "version one\n"; } }
EOF
  step "config test"; x $NG -t -p "$TMPDIR/ng" -c "$TMPDIR/ng/nginx.conf" -e "$TMPDIR/ng/logs/error.log" 2>&1 | sed "s#$TMPDIR#TMP#g"
  printf 'events {}\nhttp { server { listen bad; } }\n' > "$TMPDIR/bad.conf"
  x $NG -t -p "$TMPDIR/ng" -c "$TMPDIR/bad.conf" -e "$TMPDIR/ng/logs/error.log" 2>&1 | sed "s#$TMPDIR#TMP#g"
  ngstart $P; local U=http://127.0.0.1:$P i
  curl -s $U/
  step "reload (HUP) with a changed config"; sed -i 's/version one/version two/' "$TMPDIR/ng/nginx.conf"; kill -HUP "$NGPID"
  for i in $(seq 1 100); do [ "$(curl -s $U/)" = "version two" ] && break; sleep 0.1; done; curl -s $U/
  step "log reopening (USR1)"; mv "$TMPDIR/ng/logs/access.log" "$TMPDIR/ng/logs/access.log.1"; kill -USR1 "$NGPID"
  for i in $(seq 1 50); do [ -f "$TMPDIR/ng/logs/access.log" ] && break; sleep 0.1; done; curl -s $U/ > /dev/null; sleep 0.2
  wc -l < "$TMPDIR/ng/logs/access.log"; grep -c 'reopening logs' "$TMPDIR/ng/logs/error.log" | awk '{print ($1 > 0) ? "reopened" : "not reopened"}'
  step "graceful stop (QUIT)"; ngstop; echo "nginx exit status: $?"
  grep -oE 'signal process started|gracefully shutting down|exiting|exit' "$TMPDIR/ng/logs/error.log" | sort -u; }
