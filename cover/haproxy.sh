# SPDX-License-Identifier: BSD-2-Clause
# cover/haproxy.sh -- HAProxy 2.8 (Ubuntu's haproxy: OpenSSL, PCRE2 with its JIT, Lua 5.4, libslz, the Prometheus
# exporter) as deployed in front of web servers: HTTP load balancing (roundrobin, leastconn, consistent hashing,
# cookie persistence), ACLs, maps and header rules, regular expressions (path_reg, regsub, map_reg: PCRE2, compiled by
# its JIT), compression, Lua services, converters and fetches, TCP balancing; health checks with failover to a backup
# and back, retries with redispatch; TLS termination with SNI certificate selection, ALPN and HTTP/2, client
# certificates, TLS to the servers, SNI routing of TLS passthrough; stick tables and rate limiting; the runtime API
# (stats, server state, weights, dynamic servers), the stats page, the Prometheus exporter, and the master-worker
# reload. haproxy runs protected, opted in to its JIT engine as deployed (CV_JIT); the backends are cover/srv/echo.py
# (original Python), the clients curl, openssl, nc and socat (original).
CV_PROGS=(/usr/sbin/haproxy)
CV_JIT=("/usr/sbin/haproxy:")
CV_TIMEOUT=300

cv_setup() {
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 -subj /CN=bce-ha-ca 2> /dev/null
  local n; for n in a b cli; do
    openssl req -newkey rsa:2048 -nodes -keyout $n.key -out $n.csr -subj "/CN=$n.test" 2> /dev/null
    printf 'subjectAltName=DNS:%s.test,DNS:*.%s.test\n' $n $n > $n.ext
    openssl x509 -req -in $n.csr -CA ca.pem -CAkey ca.key -set_serial $((RANDOM + 10)) -out $n.crt -days 3650 -extfile $n.ext 2> /dev/null
    cat $n.crt $n.key > $n.pem; rm -f $n.csr $n.ext; done
  printf 'shop.test web\nstatic.test static\n' > backends.map
  printf 'shop.test gold\nstatic.test silver\n' > hosts.map
  printf '^/img/.*\\.(png|jpg)$ static\n^/v[0-9]+/ api\n' > paths.map
  cat > svc.lua <<'EOF'
core.register_service("hello", "http", function(applet)
  local body = string.format("hello from lua: %s %s q=%s\n", applet.method, applet.path, applet.qs)
  applet:set_status(200)
  applet:add_header("content-type", "text/plain")
  applet:add_header("content-length", string.len(body))
  applet:start_response()
  applet:send(body)
end)
core.register_converters("rev", function(s) return string.reverse(s) end)
core.register_fetches("words", function(txn)
  local n = 0
  for _ in string.gmatch(txn.f:path(), "[^/]+") do n = n + 1 end
  return n
end)
core.register_action("tag", { "http-req" }, function(txn) txn.http:req_set_header("X-Tag", "lua-" .. txn.f:method()) end)
EOF
}
HA=/usr/sbin/haproxy
freeport() { local p; while :; do p=$(shuf -i 20000-55000 -n 1); ss -Htan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
be() {   # http|tcp NAME [DOWNFILE] -> an echo backend on a free port; prints the port (run in $(...): pids go to a file)
  local p; p=$(freeport); setsid python3 -I "$CV_ROOT/cover/srv/echo.py" "$1" "$2" "$p" ${3:+"$3"} > /dev/null 2>&1 &
  echo "$2 $!" >> "$TMPDIR/backends"; cv_wait_port "$p" > /dev/null; echo "$p"; }
bekill() { kill "$(awk -v n="$1" '$1 == n {print $2}' "$TMPDIR/backends")"; }
bestop() { local n p; while read -r n p; do kill "$p" 2> /dev/null; done < "$TMPDIR/backends"; : > "$TMPDIR/backends"; }
haconf() {   # < config with @T@ @W@ and @NAME@ ports (set in the PORTS assoc array) -> $TMPDIR/ha.cfg
  local s k; s=$(sed "s#@T@#$TMPDIR#g; s#@W@#$PWD#g"); for k in "${!PORTS[@]}"; do s=${s//@$k@/${PORTS[$k]}}; done; printf '%s\n' "$s" > "$TMPDIR/ha.cfg"; }
HAHEAD='global
  stats socket @T@/admin.sock mode 600 level admin expose-fd listeners
  lua-load @W@/svc.lua
  nbthread 2
  tune.ssl.default-dh-param 2048
defaults
  mode http
  timeout connect 2s
  timeout client 10s
  timeout server 10s
  timeout check 1s'
hastart_on() { local p=$1; shift; xb $HA -db -f "$TMPDIR/ha.cfg" "$@"; HAPID=$!; cv_wait_port "$p"; }
hastop() { kill -USR1 "$HAPID" 2> /dev/null; cv_exit "$HAPID" 30; }   # soft stop
api() { echo "$*" | socat -t 5 - "unix-connect:$TMPDIR/admin.sock"; }
srvstate() { api "show stat" | awk -F, -v b="$1" '$1 == b && $2 != "BACKEND" && $2 != "FRONTEND" {print $2, $18}'; }   # backend -> "server status"
waitstate() { local i; for i in $(seq 1 100); do [ "$(srvstate "$1" | tr '\n' ' ')" = "$2" ] && return 0; sleep 0.1; done; echo "waitstate: $1 is '$(srvstate "$1" | tr '\n' ' ')', not '$2'"; }
h() { curl -s -o "$TMPDIR/body" -D - "$@" | tr -d '\r' | grep -iE '^(HTTP/[0-9.]+ [0-9]+|(content-type|content-encoding|location|x-[a-z-]+|set-cookie|vary):)'; cat "$TMPDIR/body"; }
hs() { curl -s -o /dev/null -w '%{http_code}\n' "$@"; }

sc_http_lb() {
  declare -A PORTS=([P]=$CV_PORT [P2]=$CV_PORT2 [B1]=$(be http w1) [B2]=$(be http w2) [B3]=$(be http a1) [B4]=$(be http a2) [T1]=$(be tcp t1) [T2]=$(be tcp t2))
  haconf <<EOF
$HAHEAD
frontend fe
  bind 127.0.0.1:@P@
  acl is_api path_beg /api/
  acl bad path_reg -i ^/(admin|\.git)(/|$)
  acl numeric_user path_reg ^/user/[0-9]+$
  http-request deny deny_status 403 if bad
  http-request return status 200 content-type text/plain lf-string "user ok %[path] words=%[lua.words]\n" if numeric_user
  http-request redirect location %[path,regsub(^/old/,/new/)] code 301 if { path_beg /old/ }
  http-request use-service lua.hello if { path /lua }
  http-request lua.tag if { path_beg /tagged }
  http-request set-header X-Forwarded-For 10.1.2.3
  http-request set-header X-Tag %[req.hdr(host),lower,map(@W@/hosts.map,none)] unless { path_beg /tagged }
  http-request set-var(txn.rev) req.hdr(x-in),lua.rev if { req.hdr(x-in) -m found }
  http-response set-header X-Rev %[var(txn.rev)] if { var(txn.rev) -m found }
  http-response set-header X-Via haproxy
  use_backend api if is_api
  use_backend %[path,map_reg(@W@/paths.map)] if { path,map_reg(@W@/paths.map) -m found }
  use_backend %[req.hdr(host),lower,map(@W@/backends.map,web)]
backend web
  balance roundrobin
  server w1 127.0.0.1:@B1@
  server w2 127.0.0.1:@B2@
backend static
  server w2 127.0.0.1:@B2@
backend api
  balance uri
  hash-type consistent
  http-request replace-path /api/(.*) /v1/\1
  compression algo gzip
  compression type text/plain
  server a1 127.0.0.1:@B3@
  server a2 127.0.0.1:@B4@
frontend tcp_fe
  mode tcp
  bind 127.0.0.1:@P2@
  default_backend tcp_be
backend tcp_be
  mode tcp
  balance roundrobin
  server t1 127.0.0.1:@T1@
  server t2 127.0.0.1:@T2@
EOF
  hastart_on "$CV_PORT"; local U=http://127.0.0.1:$CV_PORT i
  step "roundrobin, maps, header rules"; for i in 1 2 3 4; do curl -s $U/page$i; done
  curl -s -H 'Host: shop.test' $U/x; curl -s -H 'Host: STATIC.test' $U/y; h $U/img/logo.png; curl -s $U/v2/thing
  step "regular expressions, redirects, deny, Lua"; hs $U/admin/x; hs $U/.git/config; hs $U/administrator; curl -s $U/user/42; curl -s $U/user/42x
  h $U/old/a/b; curl -s "$U/lua?x=1"; curl -s -X POST -d 'k=v' $U/lua; curl -s $U/tagged; h -H 'X-In: stressed' $U/r
  step "consistent hashing, compression"; for i in a b c a b c; do curl -s $U/api/$i; done
  curl -s -o /dev/null -D - -H 'Accept-Encoding: gzip' $U/api/big | tr -d '\r' | grep -iE '^(HTTP/|content-encoding|vary|x-server)'; curl -s --compressed $U/api/big | md5sum
  step "TCP balancing"; for i in 1 2 3 4; do printf 'hello %s\n' $i | nc -N 127.0.0.1 "$CV_PORT2"; done
  hastop; bestop; }
sc_health_failover() {
  declare -A PORTS=([P]=$CV_PORT [B1]=$(be http w1 "$TMPDIR/down1") [B2]=$(be http w2 "$TMPDIR/down2") [B3]=$(be http bk))
  haconf <<EOF
$HAHEAD
frontend fe
  bind 127.0.0.1:@P@
  default_backend web
backend web
  balance roundrobin
  option httpchk GET /health
  http-check expect status 200
  retries 2
  option redispatch
  default-server inter 100ms fall 2 rise 2
  server w1 127.0.0.1:@B1@ check
  server w2 127.0.0.1:@B2@ check
  server bk 127.0.0.1:@B3@ check backup
EOF
  hastart_on "$CV_PORT"; local U=http://127.0.0.1:$CV_PORT i
  waitstate web "w1 UP w2 UP bk UP "; srvstate web; for i in 1 2 3 4; do curl -s $U/a$i; done
  step "w1 fails its health check"; touch "$TMPDIR/down1"; waitstate web "w1 DOWN w2 UP bk UP "; srvstate web; for i in 1 2 3; do curl -s $U/b$i; done
  step "w2 fails too: the backup serves"; touch "$TMPDIR/down2"; waitstate web "w1 DOWN w2 DOWN bk UP "; for i in 1 2; do curl -s $U/c$i; done
  step "both recover"; rm -f "$TMPDIR/down1" "$TMPDIR/down2"; waitstate web "w1 UP w2 UP bk UP "; srvstate web; for i in 1 2 3 4; do curl -s $U/d$i | cut -d' ' -f1; done | sort | uniq -c   # which came back first sets roundrobin's next pick
  step "w2's process dies: retries and redispatch, then its check fails"
  bekill w2; for i in 1 2 3 4 5 6; do hs $U/e$i; done; waitstate web "w1 UP w2 DOWN bk UP "; srvstate web
  api "show servers state web" | awk 'NR > 2 {print $4, $6, $7}'   # srv_name srv_op_state srv_admin_state
  hastop; bestop; }
sc_tls_h2() {
  declare -A PORTS=([P]=$CV_PORT [S]=$CV_PORT2 [R]=$(freeport) [B1]=$(be http w1))
  haconf <<EOF
$HAHEAD
frontend fs
  bind 127.0.0.1:@S@ ssl crt @W@/a.pem crt @W@/b.pem alpn h2,http/1.1 ca-file @W@/ca.pem verify optional ssl-min-ver TLSv1.2
  http-request return status 200 content-type text/plain lf-string "sni=%[ssl_fc_sni] alpn=%[ssl_fc_alpn] proto=%[ssl_fc_protocol] ver=%[req.ver] cert=%[ssl_c_used] cn=%[ssl_c_s_dn(cn)]\n" if { path /who }
  default_backend web
backend web
  server w1 127.0.0.1:@B1@
frontend sni_router
  mode tcp
  bind 127.0.0.1:@P@
  tcp-request inspect-delay 2s
  tcp-request content accept if { req.ssl_hello_type 1 }
  use_backend passthrough if { req.ssl_sni -m end .b.test }
  default_backend refuse
backend passthrough
  mode tcp
  server s 127.0.0.1:@S@
backend refuse
  mode tcp
  tcp-request content reject
frontend reencrypt
  bind 127.0.0.1:@R@
  default_backend to_tls
backend to_tls
  server t 127.0.0.1:@S@ ssl verify required ca-file @W@/ca.pem sni str(a.test) alpn http/1.1
EOF
  hastart_on "$CV_PORT2"; cv_wait_port "${PORTS[P]}"; cv_wait_port "${PORTS[R]}"; local S=$CV_PORT2 C=(--cacert ca.pem)
  step "SNI certificate selection, ALPN, HTTP/2"
  curl -s "${C[@]}" --resolve a.test:$S:127.0.0.1 https://a.test:$S/who; curl -s "${C[@]}" --resolve x.b.test:$S:127.0.0.1 https://x.b.test:$S/who
  curl -s "${C[@]}" --http1.1 --resolve a.test:$S:127.0.0.1 https://a.test:$S/who; curl -s "${C[@]}" --tlsv1.2 --tls-max 1.2 --resolve a.test:$S:127.0.0.1 https://a.test:$S/who
  curl -s "${C[@]}" --cert cli.pem --resolve a.test:$S:127.0.0.1 https://a.test:$S/who
  curl -s "${C[@]}" --resolve b.test:$S:127.0.0.1 https://b.test:$S/page -o /dev/null -w '%{http_version} %{http_code}\n'
  curl -s "${C[@]}" --resolve b.test:$S:127.0.0.1 https://b.test:$S/page
  echo | openssl s_client -connect 127.0.0.1:$S -servername b.test -CAfile ca.pem 2> /dev/null | grep -E '^subject=|Verify return code'
  step "SNI routing of TLS passthrough"
  curl -s "${C[@]}" --resolve y.b.test:${PORTS[P]}:127.0.0.1 https://y.b.test:${PORTS[P]}/who
  curl -s "${C[@]}" --resolve a.test:${PORTS[P]}:127.0.0.1 https://a.test:${PORTS[P]}/who; echo "refused: $?"
  step "TLS to the server"; curl -s http://127.0.0.1:${PORTS[R]}/who
  hastop; bestop; }
sc_stick_ratelimit() {
  declare -A PORTS=([P]=$CV_PORT [P2]=$CV_PORT2 [B1]=$(be http w1) [B2]=$(be http w2))
  haconf <<EOF
$HAHEAD
frontend fe
  bind 127.0.0.1:@P@
  acl bot hdr_reg(user-agent) -i (googlebot|crawler|spider)\b
  http-request deny deny_status 403 if bot
  http-request set-header X-Real %[path,regsub(/+,/,g),regsub(\.php$,.html,i)]
  default_backend web
backend web
  balance roundrobin
  cookie SRV insert indirect nocache
  server w1 127.0.0.1:@B1@ cookie s1
  server w2 127.0.0.1:@B2@ cookie s2
frontend limited
  bind 127.0.0.1:@P2@
  stick-table type ip size 1k expire 1m store http_req_rate(1m),gpc0,conn_cnt
  http-request track-sc0 src
  http-request sc-inc-gpc0(0) if { path_beg /count }
  http-request deny deny_status 429 if { sc_http_req_rate(0) gt 5 }
  default_backend web
EOF
  hastart_on "$CV_PORT"; cv_wait_port "$CV_PORT2"; local U=http://127.0.0.1:$CV_PORT i
  step "regular expressions on headers and paths"; hs -A 'Googlebot/2.1' $U/; hs -A 'my-crawler 1.0' $U/; hs -A 'robot' $U/; curl -s $U//a///b.php
  step "cookie persistence"; h $U/login; for i in 1 2 3; do curl -s -b 'SRV=s2' $U/p$i; done; for i in 1 2; do curl -s -b 'SRV=s1' $U/q$i; done
  step "rate limiting: 5 requests a minute"; for i in 1 2 3 4 5 6 7 8; do hs http://127.0.0.1:$CV_PORT2/count$i; done
  api "show table limited" | sed -E 's/^0x[0-9a-f]+: //; s/ exp=[0-9]+//'
  api "clear table limited"; hs http://127.0.0.1:$CV_PORT2/after
  hastop; bestop; }
sc_runtime_reload() {
  declare -A PORTS=([P]=$CV_PORT [P2]=$CV_PORT2 [B1]=$(be http w1) [B2]=$(be http w2) [B3]=$(be http w3))
  haconf <<EOF
$HAHEAD
frontend fe
  bind 127.0.0.1:@P@
  http-request return status 200 content-type text/plain string "config version ONE\n" if { path /version }
  default_backend web
frontend stats
  bind 127.0.0.1:@P2@
  http-request use-service prometheus-exporter if { path /metrics }
  stats enable
  stats uri /stats
backend web
  balance roundrobin
  server w1 127.0.0.1:@B1@
  server w2 127.0.0.1:@B2@
EOF
  hastart_on "$CV_PORT" -W -S "$TMPDIR/master.sock"; cv_wait_port "$CV_PORT2"; local U=http://127.0.0.1:$CV_PORT i
  step "runtime API"; api "show info" | grep -E '^(Name|Nbthread|Process_num|MaxConn):'
  srvstate web; api "disable server web/w1"; for i in 1 2 3; do curl -s $U/a$i; done; api "enable server web/w1"
  api "set weight web/w2 0"; for i in 1 2 3; do curl -s $U/b$i; done; api "get weight web/w2"; api "set weight web/w2 100%"
  api "set server web/w1 state maint"; srvstate web; curl -s $U/c; api "set server web/w1 state ready"
  step "dynamic servers"; api "add server web/w3 127.0.0.1:${PORTS[B3]}"; api "enable server web/w3"; for i in 1 2 3; do curl -s $U/d$i; done
  api "disable server web/w3"; api "del server web/w3"; srvstate web
  step "stats page, Prometheus exporter"
  curl -s "http://127.0.0.1:$CV_PORT2/stats;csv" | head -1 | tr ',' '\n' | head -20 | tr '\n' ' '; echo
  curl -s "http://127.0.0.1:$CV_PORT2/metrics" | grep -oE '^haproxy_[a-z_]+' | sort -u | wc -l
  curl -s "http://127.0.0.1:$CV_PORT2/metrics" | grep -E '^haproxy_server_status\{proxy="web",server="w1",state="UP"\}'
  step "master-worker reload"; curl -s $U/version
  sed -i 's/config version ONE/config version TWO/' "$TMPDIR/ha.cfg"
  echo reload | socat -t 10 - "unix-connect:$TMPDIR/master.sock" | grep -E '^(Success|--)' | head -1
  for i in $(seq 1 100); do [ "$(curl -s $U/version)" = "config version TWO" ] && break; sleep 0.1; done; curl -s $U/version
  echo "show proc" | socat -t 5 - "unix-connect:$TMPDIR/master.sock" | awk '$2 == "master" {print "master reloads:", $3}'
  hastop; echo "haproxy exit status: $?"; bestop; }
