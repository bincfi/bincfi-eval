# SPDX-License-Identifier: BSD-2-Clause
# cover/bind9.sh -- BIND 9.18 (Ubuntu's bind9, bind9-utils, bind9-dnsutils): an authoritative named answering every
# common record type over UDP and TCP, zone checks and compilation, DNSSEC (keys made once, the zone signed with
# RSA, which signs deterministically, and fixed times; dnssec-verify, delv validating against the key), TSIG-signed
# zone transfer to a secondary named with NOTIFY, dynamic updates with nsupdate and the journal, and rndc control.
# named, dig, delv, nsupdate, rndc and the dnssec-* tools run protected. named logs to its stderr (not compared).
CV_PROGS=(/usr/sbin/named /usr/bin/dig /usr/bin/delv /usr/bin/host /usr/bin/nsupdate /usr/sbin/rndc /usr/bin/named-checkconf
          /usr/bin/named-checkzone /usr/bin/named-compilezone /usr/bin/named-journalprint /usr/bin/dnssec-signzone
          /usr/bin/dnssec-verify /usr/bin/dnssec-dsfromkey /usr/bin/dnssec-keygen)
CV_TIMEOUT=600

cv_setup() {
  cat > example.test.zone <<'EOF'
$TTL 3600
@        IN SOA  ns1.example.test. hostmaster.example.test. ( 2026122801 3600 900 604800 300 )
@        IN NS   ns1.example.test.
@        IN NS   ns2.example.test.
@        IN MX   10 mail.example.test.
@        IN MX   20 mail2.example.test.
@        IN TXT  "v=spf1 mx -all"
@        IN TXT  "a long text record with several strings" "second string" "third"
@        IN CAA  0 issue "letsencrypt.org"
ns1      IN A    127.0.0.1
ns2      IN A    127.0.0.2
mail     IN A    192.0.2.25
mail2    IN AAAA 2001:db8::25
www      IN A    192.0.2.80
www      IN A    192.0.2.81
www      IN AAAA 2001:db8::80
web      IN CNAME www
*.wild   IN A    192.0.2.99
_http._tcp IN SRV 10 5 80 www.example.test.
host1    IN HINFO "x86-64" "Linux"
host1    IN SSHFP 4 2 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
sub      IN NS   ns.sub.example.test.
ns.sub   IN A    192.0.2.53
naptr    IN NAPTR 100 10 "S" "SIP+D2U" "" _sip._udp.example.test.
tlsa._443._tcp IN TLSA 3 1 1 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
EOF
  cat > 2.0.192.in-addr.arpa.zone <<'EOF'
$TTL 3600
@  IN SOA ns1.example.test. hostmaster.example.test. 1 3600 900 604800 300
@  IN NS  ns1.example.test.
25 IN PTR mail.example.test.
80 IN PTR www.example.test.
EOF
  # keys are made once: both runs use the same; RSA signatures are deterministic, so the signed zone compares
  dnssec-keygen -q -a RSASHA256 -b 2048 -f KSK -K . signed.test > ksk.name
  dnssec-keygen -q -a RSASHA256 -b 1024 -K . signed.test > zsk.name
  sed 's/example\.test\./signed.test./g' example.test.zone > signed.test.zone
  for k in $(cat ksk.name zsk.name); do echo "\$INCLUDE $k.key" >> signed.test.zone; done
  tsig-keygen -a hmac-sha256 xfer-key > xfer.key; tsig-keygen -a hmac-sha256 ddns-key > ddns.key; tsig-keygen -a hmac-sha256 rndc-key > rndc.key
}
N=/usr/sbin/named
conf() {   # name port ctlport extra-zones -> the config of one named, in its own directory
  mkdir -p "$1"; cat > "$1/named.conf" <<EOF
include "$PWD/xfer.key"; include "$PWD/ddns.key"; include "$PWD/rndc.key";
options { directory "$PWD/$1"; pid-file none; listen-on port $2 { 127.0.0.1; }; listen-on-v6 { none; };
  recursion no; dnssec-validation no; notify explicit; also-notify { }; allow-transfer { key xfer-key; };
  session-keyfile "$PWD/$1/session.key"; managed-keys-directory "$PWD/$1"; querylog no; };
controls { inet 127.0.0.1 port $3 allow { 127.0.0.1; } keys { rndc-key; }; };
$4
EOF
}
start() { xb $N -g -c "$PWD/$1/named.conf" -n 2; eval "NM_$1=\$!"; cv_wait_port "$2"; cv_wait_port "$3"; }
stopn() { local n; for n in "$@"; do eval "cv_stop \$NM_$n"; done; }
d() { x dig @127.0.0.1 -p "$CV_PORT" +nocmd +nostats +noquestion +nocomments "$@"; }   # protected dig, the answer only
primary() {   # $1: extra zone text
  conf p "$CV_PORT" "$CV_PORT2" "zone \"example.test\" { type primary; file \"$PWD/example.test.zone\"; };
zone \"2.0.192.in-addr.arpa\" { type primary; file \"$PWD/2.0.192.in-addr.arpa.zone\"; };
$1"; start p "$CV_PORT" "$CV_PORT2"; }

sc_authoritative() {
  x named-checkconf -z /dev/null 2>&1; primary
  step checks; x named-checkconf "$PWD/p/named.conf"; x named-checkzone example.test example.test.zone | tail -1
  x named-compilezone -q -f text -F raw -o ex.raw example.test example.test.zone; x named-compilezone -q -f raw -F text -o - example.test ex.raw | sort; rm ex.raw   # raw holds the time
  step queries; local t; for t in SOA NS MX TXT CAA A AAAA SRV HINFO SSHFP NAPTR TLSA ANY; do d +noall +answer "$t" example.test | sort; done
  d www.example.test A +noall +answer | sort; d web.example.test +noall +answer | sort; d anything.wild.example.test +short; d _http._tcp.example.test SRV +short
  d host1.example.test SSHFP +short; d tlsa._443._tcp.example.test TLSA +short; d naptr.example.test NAPTR +short
  d -x 192.0.2.80 +short; d nothere.example.test +noall +comments | grep -o 'status: [A-Z]*'
  d foo.sub.example.test +noall +authority +additional | sort; d example.org +noall +comments | grep -o 'status: [A-Z]*'
  d +tcp mail2.example.test AAAA +short; d +bufsize=512 +ignore TXT example.test +noall +comments | grep -oE 'status: [A-Z]*|flags: [a-z ]*'
  x host -p "$CV_PORT" -t MX example.test 127.0.0.1 | tail -n +4 | sort; x host -p "$CV_PORT" www.example.test 127.0.0.1 | tail -n +4 | sort
  step "AXFR: refused without the key, then with it"; d AXFR example.test | grep -E 'Transfer failed|^[a-z]' | head -3
  x dig @127.0.0.1 -p "$CV_PORT" -k xfer.key AXFR example.test +nocmd +nostats +noquestion +nocomments | grep -v TSIG | sort
  stopn p; }
sc_dnssec() {
  local Z=signed.test
  x dnssec-signzone -q -K . -S -o $Z -s 20260101000000 -e 20360101000000 -T 3600 -O full -f $Z.signed -3 aabbccdd -H 5 $Z.zone > /dev/null; echo "sign rc $?"
  x dnssec-signzone -q -K . -S -o $Z -s 20260101000000 -e 20360101000000 -O full -f $Z.nsec $Z.zone > /dev/null
  local f; for f in $Z.signed $Z.nsec; do echo "$f: $(grep -c RRSIG $f) RRSIG, canonical $(grep -v '^;' $f | sort | sha256sum | cut -c1-16)"; done   # order and a time vary
  x dnssec-verify -q -o $Z $Z.signed; echo "verify nsec3 rc $?"; x dnssec-verify -q -o $Z $Z.nsec; echo "verify nsec rc $?"
  x dnssec-dsfromkey -2 "$(cat ksk.name).key"; x dnssec-dsfromkey -a SHA-384 "$(cat ksk.name).key"
  primary "zone \"$Z\" { type primary; file \"$PWD/$Z.signed\"; };"
  d +dnssec www.$Z A +noall +answer | awk '{print $4}' | sort | uniq -c
  d +dnssec nothere.$Z +noall +authority | awk '{print $4}' | sort | uniq -c; d DNSKEY $Z +short | awk '{print $1, $2, $3}' | sort
  step "delv validates against the KSK"
  awk '$3 == "DNSKEY" && $4 == 257 {printf "trust-anchors { \"%s\" static-key %s %s %s \"", $1, $4, $5, $6; for (i = 7; i <= NF; i++) printf "%s", $i; print "\"; };"}' \
      "$(cat ksk.name).key" > anchor.conf
  x delv @127.0.0.1 -p "$CV_PORT" -a anchor.conf +root=$Z www.$Z A +nortrace 2>&1 | grep -v '^;; ' | awk '/fully validated|unsigned|failed|resolution/ {print; next} $1 !~ /^;/ && NF {print $1, $3, $4}' | sort -u
  x delv @127.0.0.1 -p "$CV_PORT" -a anchor.conf +root=$Z nothere.$Z A 2>&1 | grep -oE 'fully validated|ncache nxdomain|resolution failed: [a-zA-Z ]+|negative response, fully validated' | sort -u
  stopn p; rm -f $Z.signed $Z.nsec; }
sc_dynamic_update() {
  cp example.test.zone dyn.zone
  conf p "$CV_PORT" "$CV_PORT2" "zone \"example.test\" { type primary; file \"$PWD/dyn.zone\"; update-policy { grant ddns-key zonesub ANY; }; };"
  start p "$CV_PORT" "$CV_PORT2"
  printf 'server 127.0.0.1 %s\nzone example.test\nupdate add new1.example.test 300 A 192.0.2.10\nupdate add new1.example.test 300 TXT "added"\nupdate delete www.example.test AAAA\nsend\n' "$CV_PORT" \
    | x nsupdate -k ddns.key; echo "nsupdate rc $?"
  printf 'server 127.0.0.1 %s\nzone example.test\nprereq nxdomain new1.example.test\nupdate add new1.example.test 300 A 192.0.2.11\nsend\n' "$CV_PORT" | x nsupdate -k ddns.key 2>&1
  printf 'server 127.0.0.1 %s\nzone example.test\nupdate add nokey.example.test 300 A 192.0.2.12\nsend\n' "$CV_PORT" | x nsupdate 2>&1
  d new1.example.test ANY +short | sort; d www.example.test AAAA +short; d SOA example.test +short | awk '{print $3}'
  x named-journalprint dyn.zone.jnl | sort
  x rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key sync -clean example.test; local i; for i in $(seq 1 50); do grep -q ^new1 dyn.zone && [ ! -e dyn.zone.jnl ] && break; sleep 0.1; done; ls dyn.zone.jnl 2> /dev/null
  grep -E '^new1|^www' dyn.zone | sort
  x rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key freeze example.test; echo '$ORIGIN example.test.' >> dyn.zone; echo 'extra IN A 192.0.2.77' >> dyn.zone
  x rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key thaw example.test; sleep 0.5; d extra.example.test +short
  stopn p; }
freeport() { local p; while :; do p=$(shuf -i 20000-60000 -n 1); ss -Htuan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
sc_secondary() {
  local P2; P2=$(freeport); primary; sed -i 's/notify explicit; also-notify { };/notify explicit; also-notify { 127.0.0.1 port '"$P2"' key xfer-key; };/' p/named.conf
  x rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key reconfig
  local C2; C2=$(freeport)
  conf s "$P2" "$C2" "zone \"example.test\" { type secondary; primaries { 127.0.0.1 port $CV_PORT key xfer-key; }; file \"$PWD/s/example.test.bk\"; };"
  start s "$P2" "$C2"; local i; for i in $(seq 1 50); do [ -s s/example.test.bk ] && break; sleep 0.2; done
  x dig @127.0.0.1 -p "$P2" +short www.example.test | sort; x dig @127.0.0.1 -p "$P2" +short MX example.test | sort
  x named-compilezone -q -f raw -F text -o - example.test s/example.test.bk | sort | head -12
  step "NOTIFY after a serial change"; sed -i 's/2026122801/2026122802/; $a newhost IN A 192.0.2.42' example.test.zone
  x rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key reload example.test
  for i in $(seq 1 50); do [ "$(dig @127.0.0.1 -p "$P2" +short newhost.example.test)" = 192.0.2.42 ] && break; sleep 0.2; done
  x dig @127.0.0.1 -p "$P2" +short newhost.example.test; x dig @127.0.0.1 -p "$P2" +short SOA example.test | awk '{print $3}'
  x rndc -s 127.0.0.1 -p "$C2" -k rndc.key retransfer example.test; x rndc -s 127.0.0.1 -p "$C2" -k rndc.key zonestatus example.test | grep -E '^(name|type|serial|files)'
  stopn s p; rm -rf s p; }   # p/named.conf names the run-time port
sc_rndc() {
  primary; local R=(rndc -s 127.0.0.1 -p "$CV_PORT2" -k rndc.key)
  x "${R[@]}" status | grep -E '^(number of zones|debug level|xfers running|query logging|recursive clients|server is up)' | sed 's/(.*)//'
  x "${R[@]}" querylog on; d www.example.test +short | sort; x "${R[@]}" status | grep 'query logging'
  x "${R[@]}" zonestatus example.test | grep -E '^(name|type|serial|nodes|dynamic)'; x "${R[@]}" reload; x "${R[@]}" reload example.test
  x "${R[@]}" stats; grep -E '^\+\+ |QUERY|queries resulted in successful answer' p/named.stats | sed 's/^ *[0-9]* //' | sort -u
  x "${R[@]}" dumpdb -all; sleep 0.5; grep -c . p/named_dump.db > /dev/null && echo dumped
  x "${R[@]}" notrace; x "${R[@]}" trace 3; x "${R[@]}" notrace; x "${R[@]}" zonestatus nosuch.test 2>&1; x "${R[@]}" -k ddns.key status 2>&1 | head -1
  x "${R[@]}" stop; cv_exit "$NM_p" 30; echo "named stopped"
  rm -f p/named.stats p/named_dump.db; }
