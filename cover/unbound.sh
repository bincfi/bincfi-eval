# SPDX-License-Identifier: BSD-2-Clause
# cover/unbound.sh -- Unbound 1.19 (Ubuntu's unbound): a validating recursive resolver in front of an authoritative
# server (an original BIND named serving a signed zone, a stub zone and a deliberately broken zone), local zones and
# data, the cache and its prefetch, DNSSEC validation (secure, insecure, bogus), DNS over TLS and DNS over HTTPS
# (OpenSSL, nghttp2), access control, and unbound-control over TLS (status, local data, cache dump and load, flush,
# statistics). unbound, unbound-control and unbound-checkconf run protected; the clients are original.
CV_PROGS=(/usr/sbin/unbound /usr/sbin/unbound-control /usr/sbin/unbound-checkconf)
CV_TIMEOUT=600

cv_setup() {
  cat > good.test.zone <<'EOF'
$TTL 300
@    IN SOA ns.good.test. h.good.test. 1 3600 900 604800 300
@    IN NS  ns.good.test.
ns   IN A   127.0.0.1
www  IN A   192.0.2.10
www  IN AAAA 2001:db8::10
api  IN CNAME www
@    IN MX  10 mail.good.test.
mail IN A   192.0.2.25
@    IN TXT "hello from good.test"
EOF
  sed 's/good\.test/bad.test/g; s/192\.0\.2\./198.51.100./' good.test.zone > bad.test.zone
  sed 's/good\.test/plain.test/g; s/192\.0\.2\./203.0.113./' good.test.zone > plain.test.zone
  local z; for z in good.test bad.test; do
    dnssec-keygen -q -a RSASHA256 -b 2048 -f KSK -K . $z > $z.ksk; dnssec-keygen -q -a RSASHA256 -b 1024 -K . $z > $z.zsk
    dnssec-signzone -q -K . -S -o $z -s 20260101000000 -e 20360101000000 -O full -f $z.signed $z.zone > /dev/null; done
  # bad.test: a signature that no longer matches its data (the validator must answer SERVFAIL)
  sed -i 's/^\(www\.bad\.test\.[[:space:]]*300[[:space:]]*IN[[:space:]]*A[[:space:]]*\)198\.51\.100\.10/\1198.51.100.66/' bad.test.signed
  { grep -h 'DNSKEY.*257' good.test.signed bad.test.signed | grep -v RRSIG; } | awk '{$2 = ""; print}' > anchors.txt
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout tls.key -out tls.pem -days 3650 -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 2> /dev/null
  mkdir ctl; unbound-control-setup -d ctl > /dev/null 2>&1
}
U=/usr/sbin/unbound
auth() {   # the authoritative server (original named) on CV_PORT2
  mkdir -p ns; cat > ns/named.conf <<EOF
options { directory "$PWD/ns"; pid-file none; listen-on port $CV_PORT2 { 127.0.0.1; }; listen-on-v6 { none; };
  recursion no; dnssec-validation no; session-keyfile "$PWD/ns/session.key"; };
zone "good.test" { type primary; file "$PWD/good.test.signed"; };
zone "bad.test" { type primary; file "$PWD/bad.test.signed"; };
zone "plain.test" { type primary; file "$PWD/plain.test.zone"; };
EOF
  /usr/sbin/named -g -c "$PWD/ns/named.conf" -n 1 2> "$TMPDIR/named.log" & NS=$!; cv_wait_port "$CV_PORT2"; }
CP=; TP=; HP=
freeport() { local p; while :; do p=$(shuf -i 20000-60000 -n 1); ss -Htuan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
ub() {   # [extra server: lines] -> a protected unbound on CV_PORT (+ DoT, DoH, control ports)
  CP=$(freeport); TP=$(freeport); HP=$(freeport)
  cat > unbound.conf <<EOF
server:
  interface: 127.0.0.1@$CV_PORT
  interface: 127.0.0.1@$TP
  interface: 127.0.0.1@$HP
  tls-port: $TP
  https-port: $HP
  tls-service-key: "$PWD/tls.key"
  tls-service-pem: "$PWD/tls.pem"
  do-ip6: no
  username: ""
  chroot: ""
  directory: "$PWD"
  pidfile: ""
  use-syslog: no
  logfile: "$TMPDIR/unbound.log"
  verbosity: 1
  num-threads: 2
  do-not-query-localhost: no
  trust-anchor-file: "$PWD/anchors.txt"
  val-log-level: 2
  prefetch: yes
  minimal-responses: no
  access-control: 127.0.0.0/8 allow
  local-zone: "corp.internal." static
  local-data: "corp.internal. 3600 IN SOA ns.corp.internal. h.corp.internal. 1 3600 900 604800 300"
  local-data: "intranet.corp.internal. 3600 IN A 10.1.2.3"
  local-data: 'intranet.corp.internal. 3600 IN TXT "internal site"'
  local-data-ptr: "10.1.2.3 intranet.corp.internal."
  local-zone: "ads.example." always_nxdomain
  local-zone: "redirect.example." redirect
  local-data: "redirect.example. 60 IN A 10.9.9.9"
  local-zone: "test." nodefault
  domain-insecure: "plain.test."
$1
stub-zone:
  name: "good.test."
  stub-addr: 127.0.0.1@$CV_PORT2
stub-zone:
  name: "bad.test."
  stub-addr: 127.0.0.1@$CV_PORT2
stub-zone:
  name: "plain.test."
  stub-addr: 127.0.0.1@$CV_PORT2
remote-control:
  control-enable: yes
  control-interface: 127.0.0.1
  control-port: $CP
  server-key-file: "$PWD/ctl/unbound_server.key"
  server-cert-file: "$PWD/ctl/unbound_server.pem"
  control-key-file: "$PWD/ctl/unbound_control.key"
  control-cert-file: "$PWD/ctl/unbound_control.pem"
EOF
  xb $U -d -c "$PWD/unbound.conf"; UB=$!; cv_wait_port "$CV_PORT"; cv_wait_port "$CP"; }
q() { dig @127.0.0.1 -p "$CV_PORT" +nocmd +nostats +noquestion "$@" | grep -oE 'status: [A-Z]+|flags: [a-z ]+;|^[^;].*|^;; (communications error|connection timed out|no servers could be reached).*' | sed -E 's/\t[0-9]+\t/\tTTL\t/'; }
uc() { x unbound-control -c "$PWD/unbound.conf" "$@"; }
down() { cv_stop "$UB" "${NS:-}"; rm -f unbound.conf; rm -rf ns; }

sc_local_zones() {
  ub; x unbound-checkconf unbound.conf
  q intranet.corp.internal A; q intranet.corp.internal TXT; q -x 10.1.2.3; q nothere.corp.internal; q tracker.ads.example
  q anything.below.redirect.example; q +tcp intranet.corp.internal A; q localhost A; q -x 127.0.0.1
  down; }
sc_validation() {
  auth; ub
  step secure; q +dnssec www.good.test A | grep -vE 'RRSIG|^$'; q api.good.test A; q good.test MX; q good.test TXT; q +dnssec nothere.good.test
  step bogus; q www.bad.test A; q +cd www.bad.test A; q mail.bad.test A
  step insecure; q www.plain.test A; q www.plain.test AAAA
  step cache; q www.good.test A; q +norec www.good.test A
  down; }
sc_tls_https() {
  auth; ub
  dig @127.0.0.1 -p "$TP" +tls +short www.good.test A; dig @127.0.0.1 -p "$TP" +tls +short intranet.corp.internal TXT
  dig @127.0.0.1 -p "$HP" +https +short www.good.test AAAA; dig @127.0.0.1 -p "$HP" +https-get +short good.test MX
  echo | openssl s_client -connect "127.0.0.1:$TP" -CAfile tls.pem -alpn dot 2> /dev/null | grep -oE '^New, TLSv1\.[0-9]|^No ALPN negotiated|^ALPN protocol: .*|Verify return code: .*' | sort -u   # not "Protocol :" (see valkey.sh)
  echo | openssl s_client -connect "127.0.0.1:$HP" -CAfile tls.pem -alpn h2 2> /dev/null | grep -E 'ALPN' | sed 's/^ *//' | sort -u
  down; }
sc_control() {
  auth; ub
  uc status | grep -E '^(is running|verbosity|threads|modules|options)' ; q www.good.test A > /dev/null; q www.plain.test A > /dev/null
  uc local_data newhost.corp.internal. 300 IN A 10.1.2.4; q newhost.corp.internal A; uc local_zone blocked.example. refuse; q x.blocked.example A
  uc local_data_remove newhost.corp.internal.; q newhost.corp.internal A; uc local_zone_remove blocked.example.
  uc list_local_zones | grep -E 'corp.internal|ads.example|redirect.example|blocked' | sort
  uc list_stubs | sort; uc list_auth_zones; uc lookup www.good.test | grep -oE 'delegation point|stub|127\.0\.0\.1@[0-9]+' | sort -u | sed 's/@[0-9]*/@PORT/'
  uc dump_cache > cache.dump; grep -cE '^www\.(good|plain)\.test\.' cache.dump
  uc flush www.good.test; uc flush_zone plain.test; uc dump_cache | grep -cE '^www\.(good|plain)\.test\.'
  uc load_cache < cache.dump; uc dump_cache | grep -cE '^www\.(good|plain)\.test\.'; rm -f cache.dump
  uc flush_bogus; uc flush_negative; uc flush_requestlist; uc verbosity 2; uc reload_keep_cache 2> /dev/null || uc reload
  cv_wait_port "$CV_PORT"; sleep 0.5; q www.good.test A
  uc stats_noreset | grep -oE '^(total\.num\.queries|num\.answer\.rcode\.(NOERROR|NXDOMAIN|SERVFAIL)|total\.num\.cachehits)=' | sort -u
  uc dump_requestlist | head -1; uc get_option num-threads; uc set_option val-log-level: 1; uc get_option val-log-level
  uc stop; cv_exit "$UB" 30; echo "unbound stopped"; down; }
