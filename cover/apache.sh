# SPDX-License-Identifier: BSD-2-Clause
# cover/apache.sh -- Apache 2.4 (event MPM) in front of PHP-FPM 8.3, as Ubuntu ships them (WordPress has its own
# scenario on prefork + mod_php): static files with mod_dir, mod_autoindex, mod_mime, ETags and ranges, mod_deflate,
# mod_rewrite, mod_headers, mod_cache with mod_cache_disk, mod_status, basic auth; PHP through mod_proxy_fcgi to two
# FPM pools (static on a Unix socket, ondemand on TCP): JSON, mbstring, intl, PCRE, sodium, hashing, sessions, file
# uploads, GD images, status codes and cookies, a fatal error, the FPM status and ping pages; mod_ssl with TLS 1.2 and
# 1.3, session resumption, mod_http2 over TLS and cleartext (h2c) with multiplexed requests; graceful restarts of
# Apache under traffic and FPM's reload (USR2: it re-executes itself; process_control_timeout lets the children finish
# their requests, as production configs set it: without it a reload fails requests in flight), log reopening and
# graceful stops. apache2 and
# php-fpm8.3 run protected; PHP-FPM is opted in to its JIT engines as deployed (CV_JIT: PCRE2, since Ubuntu's php.ini
# keeps pcre.jit on; opcache's JIT stays off, as its buffer size is 0 by default). Clients: curl, openssl (original).
CV_PROGS=(/usr/sbin/apache2 /usr/sbin/php-fpm8.3)
CV_MANIFESTS=("/usr/lib/apache2/modules/*.so" "/usr/lib/php/20230831/*.so")
CV_JIT=("/usr/sbin/php-fpm8.3:")
CV_TIMEOUT=600

cv_setup() {
  mkdir -p www/files/sub www/new www/cached www/private
  printf '<html><body>apache index</body></html>\n' > www/index.html
  seq 1 20000 | sed 's/^/static line /' > www/files/big.txt; printf 'a\n' > www/files/a.txt; printf 'b\n' > www/files/sub/b.txt
  printf 'new place\n' > www/new/doc.html; printf 'private page\n' > www/private/index.html
  cat > www/info.php <<'EOF'
<?php
header('Content-Type: text/plain');
printf("php %s sapi=%s pool=%s ver=%s\n", PHP_MAJOR_VERSION . '.' . PHP_MINOR_VERSION, PHP_SAPI, getenv('BCE_POOL'), getenv('BCE_VER'));
$s = opcache_get_status(false);
printf("opcache=%s jit=%s pcre.jit=%s\n", var_export($s['opcache_enabled'] ?? false, true), var_export($s['jit']['on'] ?? false, true), ini_get('pcre.jit'));
foreach (['mbstring', 'intl', 'json', 'sodium', 'gd', 'session', 'zlib'] as $e) echo $e, '=', extension_loaded($e) ? 'yes' : 'no', ' ';
echo "\n";
EOF
  cat > www/work.php <<'EOF'
<?php
header('Content-Type: text/plain; charset=utf-8');
$d = ['name' => 'Ünïcödé ✓', 'n' => [1, 2.5, true, null], 'nested' => ['k' => 'v']];
$j = json_encode($d, JSON_UNESCAPED_UNICODE | JSON_PRETTY_PRINT); echo $j, "\n"; var_dump(json_decode($j, true) === $d);
echo mb_strtoupper('straße ǆ ünï'), ' ', mb_substr('日本語テキスト', 2, 3), ' ', mb_strlen('日本語'), "\n";
$c = new Collator('de_DE'); $w = ['Äpfel', 'Zebra', 'apfel', 'Ofen', 'Öl']; $c->sort($w); echo implode(',', $w), "\n";
echo (new NumberFormatter('de_DE', NumberFormatter::CURRENCY))->formatCurrency(1234567.891, 'EUR'), ' | ';
echo (new IntlDateFormatter('fr_FR', IntlDateFormatter::FULL, IntlDateFormatter::SHORT, 'UTC'))->format(1767225600), "\n";
echo preg_replace_callback('/(\d{4})-(\d\d)-(\d\d)/', fn($m) => "$m[3].$m[2].$m[1]", 'from 2026-12-28 to 2027-01-01'), ' ';
echo preg_match_all('/\p{Lu}\p{Ll}+/u', 'Hello Wörld Ünïcode zzz'), ' ', implode('|', preg_split('/[\s,]+/', "a, b  c,d")), "\n";
for ($i = 0, $s = ''; $i < 2000; $i++) $s .= "item$i ";
echo preg_replace('/item(\d+)5 /', '#$1 ', $s) === $s ? 'same' : md5(preg_replace('/item(\d+)5 /', '#$1 ', $s)), "\n";
echo bin2hex(sodium_crypto_generichash('message', str_repeat('k', 32))), "\n";
$kp = sodium_crypto_sign_seed_keypair(str_repeat("\x01", 32)); echo bin2hex(sodium_crypto_sign_detached('msg', sodium_crypto_sign_secretkey($kp))), "\n";
echo hash('sha256', 'abc'), ' ', hash_hmac('sha512', 'data', 'key') === hash_hmac('sha512', 'data', 'key') ? 'hmac ok' : 'hmac bad', ' ', crc32('crc'), "\n";
$ph = password_hash('secret', PASSWORD_BCRYPT, ['cost' => 4]); var_dump(password_verify('secret', $ph), password_verify('wrong', $ph), password_get_info($ph)['algoName']);
echo strlen(gzcompress(str_repeat('abc', 1000), 9)), ' ', gzuncompress(gzcompress('round trip')), "\n";
EOF
  cat > www/session.php <<'EOF'
<?php
session_start(); $_SESSION['n'] = ($_SESSION['n'] ?? 0) + 1; $_SESSION['hist'][] = $_GET['v'] ?? '-';
header('Content-Type: text/plain'); echo 'visit ', $_SESSION['n'], ' history ', implode(',', $_SESSION['hist']), "\n";
EOF
  cat > www/post.php <<'EOF'
<?php
header('Content-Type: text/plain');
if (($_SERVER['CONTENT_TYPE'] ?? '') === 'application/json') { $in = json_decode(file_get_contents('php://input'), true); echo 'json sum=', array_sum($in['n']), ' name=', $in['name'], "\n"; exit; }
ksort($_POST); foreach ($_POST as $k => $v) echo "post $k=", is_array($v) ? implode('+', $v) : $v, "\n";
foreach ($_FILES as $k => $f) { printf("file %s name=%s size=%d err=%d md5=%s\n", $k, $f['name'], $f['size'], $f['error'], md5_file($f['tmp_name']));
  var_dump(move_uploaded_file($f['tmp_name'], getenv('BCE_TMP') . '/up-' . basename($f['name']))); }
EOF
  cat > www/img.php <<'EOF'
<?php
$im = imagecreatetruecolor(200, 120); $bg = imagecolorallocate($im, 30, 60, 90); imagefilledrectangle($im, 0, 0, 199, 119, $bg);
for ($i = 0; $i < 10; $i++) imageline($im, 0, $i * 12, 199, 119 - $i * 12, imagecolorallocate($im, 25 * $i, 255 - 25 * $i, 128));
imagestring($im, 5, 40, 50, 'bce gd', imagecolorallocate($im, 255, 255, 255)); imagefilledellipse($im, 150, 30, 40, 30, imagecolorallocatealpha($im, 255, 0, 0, 60));
$s = imagescale($im, 100, 60, IMG_BICUBIC); header('Content-Type: image/png'); imagepng($s, null, 9);
EOF
  cat > www/status.php <<'EOF'
<?php
$c = $_GET['c'] ?? '200'; http_response_code((int)$c); header('X-App: bce'); setcookie('pref', 'dark', ['path' => '/', 'httponly' => true, 'samesite' => 'Lax']);
if ($c === '302') header('Location: /new/doc.html');
if (isset($_GET['fatal'])) { undefined_function_bce(); }
echo "status $c\n";
EOF
  cat > www/cached/page.php <<'EOF'
<?php
$f = getenv('BCE_TMP') . '/cached-count'; $n = (int)@file_get_contents($f) + 1; file_put_contents($f, $n);
header('Cache-Control: public, max-age=300'); header('Content-Type: text/plain'); echo "generated $n\n";
EOF
  cat > www/slow.php <<'EOF'
<?php
usleep((int)($_GET['ms'] ?? 50) * 1000); header('Content-Type: text/plain'); echo "slow ok ", getenv('BCE_VER'), "\n";
EOF
  touch -d '2026-01-02 03:04:05 UTC' www www/* www/*/* www/files/sub/* 2> /dev/null
  printf 'alice:%s\n' "$(openssl passwd -apr1 -salt fixedsalt s3cret)" > htpasswd
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 -subj /CN=bce-apache-ca 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj /CN=localhost 2> /dev/null
  printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > srv.ext
  openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -set_serial 1 -out srv.pem -days 3650 -extfile srv.ext 2> /dev/null; rm -f srv.csr srv.ext
  head -c 300000 /dev/zero | tr '\0' 'u' > upload.bin; printf 'x,y\n1,2\n' > upload.csv
}
freeport() { local p; while :; do p=$(shuf -i 20000-55000 -n 1); ss -Htan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
FPM=/usr/sbin/php-fpm8.3 AP=/usr/sbin/apache2
fpmconf() {   # VERSION -> $TMPDIR/fpm.conf: pool www (static, Unix socket) and pool od (ondemand, TCP port $F2)
  cat > "$TMPDIR/fpm.conf" <<EOF
[global]
pid = $TMPDIR/fpm.pid
error_log = $TMPDIR/fpm.log
daemonize = no
process_control_timeout = 10s
[www]
listen = $TMPDIR/fpm-www.sock
pm = static
pm.max_children = 3
pm.status_path = /fpm-status
ping.path = /fpm-ping
env[BCE_POOL] = www
env[BCE_VER] = $1
env[BCE_TMP] = $TMPDIR
php_admin_value[session.save_path] = $TMPDIR/sess
php_admin_value[upload_tmp_dir] = $TMPDIR/upload
php_admin_value[opcache.enable] = 1
php_admin_value[display_errors] = Off
php_admin_value[error_log] = $TMPDIR/php-www.log
[od]
listen = 127.0.0.1:$F2
pm = ondemand
pm.max_children = 2
pm.process_idle_timeout = 10s
env[BCE_POOL] = od
env[BCE_VER] = $1
env[BCE_TMP] = $TMPDIR
php_admin_value[opcache.enable] = 1
php_admin_value[error_log] = $TMPDIR/php-od.log
EOF
  mkdir -p "$TMPDIR/sess" "$TMPDIR/upload"; }
apconf() {   # VERSION -> $TMPDIR/apache.conf
  local M=/usr/lib/apache2/modules m W=$PWD/www
  { for m in mpm_event authz_core authz_host authn_core authn_file auth_basic authz_user dir mime rewrite alias env setenvif headers deflate filter \
             proxy proxy_fcgi ssl socache_shmcb http2 cache cache_disk status autoindex; do echo "LoadModule ${m}_module $M/mod_$m.so"; done
    cat <<EOF
ServerName 127.0.0.1
Listen 127.0.0.1:$CV_PORT
Listen 127.0.0.1:$CV_PORT2 https
PidFile $TMPDIR/apache.pid
DefaultRuntimeDir $TMPDIR
Mutex file:$TMPDIR default
ErrorLog $TMPDIR/apache-error.log
LogLevel warn
LogFormat "%m %U%q %>s %H" bce
CustomLog $TMPDIR/access.log bce
TypesConfig /etc/mime.types
StartServers 2
ServerLimit 4
ThreadsPerChild 8
MaxRequestWorkers 32
GracefulShutdownTimeout 10
Protocols h2c http/1.1
DocumentRoot $W
DirectoryIndex index.html index.php
<Directory $W>
  Options Indexes FollowSymLinks
  AllowOverride None
  Require all granted
</Directory>
<Directory $W/private>
  AuthType Basic
  AuthName "bce"
  AuthUserFile $PWD/htpasswd
  Require valid-user
</Directory>
<FilesMatch "\.php\$">
  SetHandler "proxy:unix:$TMPDIR/fpm-www.sock|fcgi://localhost"
</FilesMatch>
ProxyPassMatch "^/od/(.*\.php)\$" "fcgi://127.0.0.1:$F2$W/\$1"
<LocationMatch "^/fpm-(status|ping)\$">
  SetHandler "proxy:unix:$TMPDIR/fpm-www.sock|fcgi://localhost"
</LocationMatch>
<Location /server-status>
  SetHandler server-status
</Location>
RewriteEngine On
RewriteRule "^/old/(.*)\$" "/new/\$1" [R=301,L]
RewriteCond "%{QUERY_STRING}" "^id=([0-9]+)\$"
RewriteRule "^/item\$" "/status.php?c=2%1" [PT,QSD]
Header set X-Config "$1"
Header always set X-Content-Type-Options nosniff
Header edit Set-Cookie "(?i)^(pref=[^;]*)" "\$1; Secure"
AddOutputFilterByType DEFLATE text/plain text/html
CacheRoot $TMPDIR/cache
CacheEnable disk /cached/
CacheHeader on
CacheIgnoreNoLastMod On
SSLSessionCache shmcb:$TMPDIR/ssl_scache(512000)
<VirtualHost 127.0.0.1:$CV_PORT2>
  SSLEngine on
  SSLCertificateFile $PWD/srv.pem
  SSLCertificateKeyFile $PWD/srv.key
  SSLProtocol -all +TLSv1.2 +TLSv1.3
  SSLSessionTickets off
  Protocols h2 http/1.1
</VirtualHost>
EOF
  } > "$TMPDIR/apache.conf"; mkdir -p "$TMPDIR/cache"; }
up() {   # [VERSION] -> php-fpm, then apache, protected
  F2=$(freeport); fpmconf "${1:-one}"; apconf "${1:-one}"
  xb $FPM -F -y "$TMPDIR/fpm.conf"; FPMPID=$!; cv_wait_file "$TMPDIR/fpm-www.sock"; cv_wait_port "$F2"
  xb $AP -f "$TMPDIR/apache.conf" -DFOREGROUND; APPID=$!; cv_wait_port "$CV_PORT"; cv_wait_port "$CV_PORT2"; }
down() { kill -TERM "$APPID" 2> /dev/null; cv_exit "$APPID" 30; local a=$?; kill -QUIT "$FPMPID" 2> /dev/null; cv_exit "$FPMPID" 30; echo "exit status: apache $a, php-fpm $?"; }
h() {   # URL [curl args] -> status line, chosen headers, body
  curl -s -o "$TMPDIR/body" -D - "$@" | tr -d '\r' \
    | grep -iE '^(HTTP/[0-9.]+ [0-9]+|(content-type|content-length|content-encoding|content-range|etag|last-modified|location|x-[a-z-]+|set-cookie|vary|www-authenticate):)'
  if grep -qaP '[\x00-\x08]' "$TMPDIR/body"; then echo "body: $(wc -c < "$TMPDIR/body") bytes, md5 $(md5sum < "$TMPDIR/body" | cut -c1-32)"; else cat "$TMPDIR/body"; fi; }
hs() { curl -s -o /dev/null -w '%{http_code}\n' "$@"; }

sc_static_mods() {
  up; local U=http://127.0.0.1:$CV_PORT
  h $U/; curl -sI $U/files/a.txt | tr -d '\r' | grep -iE '^(HTTP/|content-length|etag|accept-ranges)'; h $U/files/big.txt -r 1000-1099; echo
  step "mod_deflate, conditional requests"; h $U/files/big.txt -H 'Accept-Encoding: gzip' | head -8; curl -s --compressed $U/files/big.txt | md5sum
  local et; et=$(curl -sI $U/files/a.txt | tr -d '\r' | sed -n 's/^[Ee][Tt]ag: //p'); hs -H "If-None-Match: $et" $U/files/a.txt
  hs -H 'If-Modified-Since: Fri, 02 Jan 2026 03:04:05 GMT' $U/files/a.txt; hs -H 'If-Modified-Since: Thu, 01 Jan 2026 00:00:00 GMT' $U/files/a.txt
  step "mod_autoindex, mod_rewrite, mod_headers"; curl -s "$U/files/?F=0" | grep -oE 'href="[^"?]+"' ; h $U/old/doc.html | sed "s/:$CV_PORT/:PORT/"; h "$U/item?id=01"
  step "mod_cache (disk)"; for i in 1 2 3; do h $U/cached/page.php | grep -iE '^x-cache|^generated' | sed 's/ from .*//'; done
  step "basic auth"; hs $U/private/; hs -u alice:wrong $U/private/; curl -s -u alice:s3cret $U/private/
  step "mod_status"; curl -s "$U/server-status?auto" | grep -oE '^(ServerMPM|Server Built|BusyWorkers|IdleWorkers|Scoreboard)' | sort -u
  step "errors"; hs $U/nothing; hs -X TRACE $U/
  down; }
sc_fpm() {
  up; local U=http://127.0.0.1:$CV_PORT
  step "the static pool (Unix socket) and the ondemand pool (TCP)"; curl -s $U/info.php; curl -s $U/od/info.php
  step "PHP work: JSON, mbstring, intl, PCRE, sodium, hashing"; curl -s $U/work.php; curl -s $U/od/work.php | md5sum
  step "sessions"; for v in a b c; do curl -s -b "$TMPDIR/jar" -c "$TMPDIR/jar" "$U/session.php?v=$v"; done; ls "$TMPDIR/sess" | wc -l
  step "forms, JSON bodies, uploads"
  curl -s -d 'b=2' -d 'a=1' -d 'arr[]=x' -d 'arr[]=y' $U/post.php; curl -s -H 'Content-Type: application/json' -d '{"n":[1,2,3.5],"name":"Zoë"}' $U/post.php
  curl -s -F 'f1=@upload.bin' -F 'f2=@upload.csv;type=text/csv' -F 'note=hello' $U/post.php; md5sum < "$TMPDIR/up-upload.bin"
  step "GD"; h $U/img.php; curl -s $U/img.php -o "$TMPDIR/img.png"; identify -format '%m %wx%h\n' "$TMPDIR/img.png"
  step "status codes, headers, cookies, a fatal error"; h "$U/status.php?c=201"; h "$U/status.php?c=302" | sed "s/:$CV_PORT/:PORT/"; h "$U/status.php?c=404"; h "$U/status.php?fatal=1"
  grep -c 'undefined_function_bce' "$TMPDIR/php-www.log"
  step "FPM status and ping"; curl -s "$U/fpm-ping"; echo; curl -s "$U/fpm-status?json" | python3 -c 'import json, sys; d = json.load(sys.stdin); print(d["pool"], d["process manager"], d["total processes"])'
  down; }
sc_tls_h2() {
  up; local S=https://localhost:$CV_PORT2 R=(--resolve "localhost:$CV_PORT2:127.0.0.1" --cacert ca.pem)
  curl -s "${R[@]}" -o /dev/null -w '%{http_version} %{http_code}\n' $S/; curl -s "${R[@]}" $S/info.php
  curl -s "${R[@]}" --http1.1 -o /dev/null -w '%{http_version} %{http_code}\n' $S/info.php; curl -s "${R[@]}" --tlsv1.2 --tls-max 1.2 -o /dev/null -w '%{http_version} %{http_code}\n' $S/
  step "multiplexed HTTP/2 requests"; curl -s "${R[@]}" --parallel --parallel-immediate -w '%{http_version} %{http_code} %{size_download}\n' -o /dev/null -o /dev/null -o /dev/null -o /dev/null \
    $S/files/big.txt $S/work.php $S/img.php "$S/slow.php?ms=100" | sort
  step "h2c (cleartext HTTP/2)"; curl -s --http2-prior-knowledge -o /dev/null -w '%{http_version} %{http_code}\n' http://127.0.0.1:$CV_PORT/info.php
  curl -s --http2 -o /dev/null -w '%{http_version} %{http_code}\n' http://127.0.0.1:$CV_PORT/   # upgrade from HTTP/1.1
  step "TLS session resumption (TLS 1.2, server cache)"
  printf 'GET / HTTP/1.0\r\n\r\n' | openssl s_client -connect 127.0.0.1:$CV_PORT2 -tls1_2 -CAfile ca.pem -sess_out "$TMPDIR/sess.pem" -ign_eof 2> /dev/null | grep -aoE '^(New|Reused), TLSv1\.[0-9]|^HTTP/1\.[01] [0-9]+'
  printf 'GET / HTTP/1.0\r\n\r\n' | openssl s_client -connect 127.0.0.1:$CV_PORT2 -tls1_2 -CAfile ca.pem -sess_in "$TMPDIR/sess.pem" -ign_eof 2> /dev/null | grep -aoE '^(New|Reused), TLSv1\.[0-9]|^HTTP/1\.[01] [0-9]+'
  echo | openssl s_client -connect 127.0.0.1:$CV_PORT2 -alpn h2 -CAfile ca.pem 2> /dev/null | grep -aE '^ALPN protocol|^New, |Verify return code'
  down; }
sc_reload() {
  up one; local U=http://127.0.0.1:$CV_PORT i
  curl -s -D - -o /dev/null $U/ | tr -d '\r' | grep -i '^x-config'; curl -s "$U/slow.php"
  step "Apache graceful restart (USR1) with a changed config, under traffic"
  ( for i in $(seq 1 60); do curl -s -o /dev/null -w '%{http_code}\n' "$U/slow.php?ms=20"; done > "$TMPDIR/during" ) & local load=$!
  sleep 0.3; sed -i 's/^Header set X-Config "one"/Header set X-Config "two"/' "$TMPDIR/apache.conf"; kill -USR1 "$APPID"
  for i in $(seq 1 100); do curl -s -D - -o /dev/null $U/ | tr -d '\r' | grep -qi '^x-config: two' && break; sleep 0.1; done
  curl -s -D - -o /dev/null $U/ | tr -d '\r' | grep -i '^x-config'; wait $load; sort "$TMPDIR/during" | uniq -c
  step "PHP-FPM reload (USR2: it re-executes itself) with a changed pool"
  ( for i in $(seq 1 60); do curl -s -o /dev/null -w '%{http_code}\n' "$U/slow.php?ms=20"; done > "$TMPDIR/during2" ) & load=$!
  sleep 0.3; sed -i 's/^env\[BCE_VER\] = one/env[BCE_VER] = two/' "$TMPDIR/fpm.conf"; kill -USR2 "$FPMPID"
  for i in $(seq 1 100); do [ "$(curl -s $U/slow.php?ms=0)" = "slow ok two" ] && break; sleep 0.1; done
  curl -s "$U/slow.php?ms=0"; curl -s "$U/od/info.php" | head -1; wait $load; sort "$TMPDIR/during2" | sed 's/^50[23]$/5xx during the reload/' | sort -u
  step "log reopening (FPM USR1, Apache's own logs after a graceful restart)"
  mv "$TMPDIR/fpm.log" "$TMPDIR/fpm.log.1"; kill -USR1 "$FPMPID"; for i in $(seq 1 50); do [ -f "$TMPDIR/fpm.log" ] && break; sleep 0.1; done
  [ -f "$TMPDIR/fpm.log" ] && echo "fpm.log reopened"; grep -c 'reloading' "$TMPDIR/fpm.log.1" | awk '{print ($1 > 0) ? "fpm logged the reload" : "no reload logged"}'
  step "graceful stops (Apache WINCH, FPM QUIT)"
  kill -WINCH "$APPID"; cv_exit "$APPID" 30; echo "apache: $?"; kill -QUIT "$FPMPID"; cv_exit "$FPMPID" 30; echo "php-fpm: $?"; }
