# SPDX-License-Identifier: BSD-2-Clause
# cover/squid.sh -- Squid 6 (Ubuntu's squid, built with GnuTLS) as a caching forward proxy in front of the shared
# test server (CV_NEEDS http): cache misses, hits and revalidation on ufs, aufs and diskd stores (diskd and unlinkd
# are helper programs Squid starts: followed), range requests, CONNECT tunnels to HTTPS, access lists, basic auth
# through basic_ncsa_auth, a URL rewriter helper, logging through log_file_daemon with a deterministic format, the
# cache manager, and -k parse/reconfigure/rotate/shutdown. squid and its helpers run protected; curl is original.
# Not covered: SMP workers (their IPC sockets live in /run/squid, which belongs to the proxy user).
CV_PROGS=(/usr/sbin/squid /usr/lib/squid/basic_ncsa_auth /usr/lib/squid/url_fake_rewrite /usr/lib/squid/log_file_daemon
          /usr/lib/squid/unlinkd /usr/lib/squid/diskd /usr/lib/squid/storeid_file_rewrite)
CV_NEEDS=(http)
CV_TIMEOUT=600

cv_setup() {
  printf 'alice:%s\n' "$(openssl passwd -apr1 -salt bcesalt1 wonderland)" > passwd
  printf '%s\n' '^http://127\.0\.0\.1:[0-9]+/dir/file[0-9]+\.txt$	http://bce.store/dirfiles' > storeid.db
  # Squid keeps one address per name: with the CI runner's `::1 localhost` line it would try only ::1, where nothing listens
  echo '127.0.0.1 localhost' > hosts
}
SQ=/usr/sbin/squid
H=${CV_HTTP#http://}
conf() {   # store-type [extra lines] -> squid.conf
  local store
  case $1 in ufs) store="cache_dir ufs $PWD/cache 64 4 16";; aufs) store="cache_dir aufs $PWD/cache 64 4 16";;
             diskd) store="cache_dir diskd $PWD/cache 64 4 16 Q1=64 Q2=72";; none) store="";; esac
  cat > squid.conf <<EOF
http_port 127.0.0.1:$CV_PORT
visible_hostname bce-proxy
pid_filename $PWD/squid.pid
cache_log $TMPDIR/cache.log
cache_store_log none
coredump_dir $PWD
netdb_filename none
pinger_enable off
shutdown_lifetime 1 second
dns_nameservers 127.0.0.1
hosts_file $PWD/hosts
logformat bce %rm %ru %>Hs %Ss %<st
logfile_daemon /usr/lib/squid/log_file_daemon
access_log daemon:$PWD/access.log bce
unlinkd_program /usr/lib/squid/unlinkd
diskd_program /usr/lib/squid/diskd
cache_mem 8 MB
maximum_object_size 4 MB
$store
refresh_pattern . 60 50% 600
acl localnet src 127.0.0.0/8
acl SSL_ports port 1-65535
acl CONNECT method CONNECT
acl blocked dstdomain .blocked.example
acl forbidden urlpath_regex ^/status/403
acl manager_url url_regex -i ^cache_object:// /squid-internal-mgr/
http_access deny blocked
http_access deny forbidden
http_access allow localhost manager_url
http_access deny manager_url
$2
http_access allow localnet
http_access deny all
cachemgr_passwd none all
EOF
}
start() { [ -n "$1" ] && { x $SQ -N -z -f "$PWD/squid.conf" 2> /dev/null; }; xb $SQ -N -d 1 -f "$PWD/squid.conf"; SQP=$!; cv_wait_port "$CV_PORT"; }
# Squid 6.14 with a cache_dir aborts after "Exiting normally" (assertion store.cc:1911 "sd"): its exit status is printed
stop() { x $SQ -k shutdown -f "$PWD/squid.conf" 2> /dev/null; { cv_exit "$SQP" 30; echo "squid exit $?"; } 2> /dev/null; }
c() { curl -sS -x "127.0.0.1:$CV_PORT" -D - -o "$TMPDIR/body" "$@" | tr -d '\r' | grep -E '^(HTTP/|X-Cache:|Content-Length:|Content-Range:|Via:)' | sed 's/ (squid[^)]*)//'
      echo "body $(grep -avE 'Generated |[0-9]{2}:[0-9]{2}:[0-9]{2}' "$TMPDIR/body" | sha256sum | cut -c1-16)"; }   # error pages carry the time
# reply sizes are compared for misses only: a hit's grows with its Age header (10 s in the cache: one digit more), a
# tunnel's is TLS traffic, and the manager's info and objects pages are live reports (CPU usage 9.9% or 10.1%, clocks,
# addresses). What a scenario fetches is hashed instead (c, sha)
log() { sleep 0.5; [ -f access.log ] && sed -E "s#127\.0\.0\.1:[0-9]+#ORIGIN#g; s#(localhost|bce-proxy):[0-9]+#\1:PORT#g" access.log \
          | awk '$4 != "TCP_MISS" || $2 ~ "/squid-internal-mgr/(info|objects)$" {$5 = "SIZE"} 1'; : > access.log; }
sha() { sha256sum | cut -c1-16; }
cache_test() {   # store type
  conf "$1"; start z; x $SQ -k parse -f "$PWD/squid.conf" 2>&1 | grep -ciE 'error|fatal'
  step "miss, then hit"; c "$CV_HTTP/big"; c "$CV_HTTP/big"; c "$CV_HTTP/dir/file1.txt"; c "$CV_HTTP/dir/file1.txt"
  step "revalidation and ranges"; c -H 'Cache-Control: max-age=0' "$CV_HTTP/etag"; c "$CV_HTTP/etag"; c -r 1000-1999 "$CV_HTTP/big"
  step "uncacheable and errors"; c -X POST -d a=1 "$CV_HTTP/echo"; c "$CV_HTTP/status/404"; c "$CV_HTTP/status/403"
  c http://www.blocked.example/; c "http://127.0.0.1:1/unreachable"
  step "forty objects, twice"; local i; for i in $(seq 0 39); do c "$CV_HTTP/dir/file$i.txt"; done | sha
  for i in $(seq 0 39); do c "$CV_HTTP/dir/file$i.txt"; done | sha   # the same hash; hits show in the log
  log | sort | uniq -c | sort -k2; stop; rm -rf cache squid.conf squid.pid; }

sc_ufs() { cache_test ufs; }
sc_aufs() { cache_test aufs; }
sc_diskd() { cache_test diskd; }
sc_auth_rewrite() {
  conf none "auth_param basic program /usr/lib/squid/basic_ncsa_auth $PWD/passwd
auth_param basic children 2 startup=1
auth_param basic realm bce
acl authed proxy_auth REQUIRED
url_rewrite_program /usr/lib/squid/url_fake_rewrite
url_rewrite_children 2 startup=1
store_id_program /usr/lib/squid/storeid_file_rewrite $PWD/storeid.db
store_id_children 2 startup=1
http_access deny !authed"
  start; c "$CV_HTTP/page2.html"; c -U alice:wrong "$CV_HTTP/page2.html"; c -U alice:wonderland "$CV_HTTP/page2.html"
  c -U alice:wonderland "$CV_HTTP/json"; c -U alice:wonderland "$CV_HTTP/dir/file3.txt"; c -U alice:wonderland "$CV_HTTP/dir/file3.txt"
  log; stop; rm -f squid.conf squid.pid; }
sc_connect_mgr() {
  conf ufs; start z
  step "CONNECT to the HTTPS server"; curl -sS -x "127.0.0.1:$CV_PORT" --cacert "$CV_FX/server.crt" "$CV_HTTPS/json" || cv_broken "no tunnel to $CV_HTTPS"; echo
  curl -sS -x "127.0.0.1:$CV_PORT" --cacert "$CV_FX/server.crt" -o "$TMPDIR/body" -w '%{http_code} %{http_connect}\n' "$CV_HTTPS/big"; sha < "$TMPDIR/body"
  step "cache manager"; c "$CV_HTTP/big"
  curl -sS "http://127.0.0.1:$CV_PORT/squid-internal-mgr/info" | grep -oE 'Squid Object Cache|Number of HTTP requests received|Storage Swap size|Cache information for squid' | sort -u
  curl -sS "http://127.0.0.1:$CV_PORT/squid-internal-mgr/menu" | grep -cE 'public|protected'
  curl -sS "http://127.0.0.1:$CV_PORT/squid-internal-mgr/objects" | grep -c 'KEY'
  step "reconfigure and rotate"; x $SQ -k reconfigure -f "$PWD/squid.conf" 2> /dev/null; sleep 1; cv_wait_port "$CV_PORT"; c "$CV_HTTP/big"
  x $SQ -k rotate -f "$PWD/squid.conf" 2> /dev/null; sleep 0.5; c "$CV_HTTP/plain.txt"
  log | sort; rm -f access.log.*; stop; rm -rf cache squid.conf squid.pid; }
