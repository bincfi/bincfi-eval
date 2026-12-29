# SPDX-License-Identifier: BSD-2-Clause
# cover/memcached.sh -- memcached 1.6 (Ubuntu's memcached: libevent, OpenSSL TLS, SASL, extstore): the text protocol
# (storage, CAS, arithmetic, touch/gat) and the meta protocol (mg/ms/md/ma with flags), the binary protocol, TLS
# listeners, extstore (items written to and read back from a disk file by its IO threads), the LRU under a small
# memory limit, and many concurrent clients on 4 worker threads. Not here: warm restart (-e, SIGUSR1): 1.6.24 itself
# mostly refuses its own memory file ("restart incompatible due to setting for [stop_time]"), so it varies unprotected.
# memcached runs protected; the client is cover/srv/mc.py (original Python), which ends each request with the meta
# no-op so every reply is read whole. Counters that depend on background threads (the LRU maintainer, the crawler)
# are printed as facts (evictions happened, the last key is there), not as numbers.
CV_PROGS=(/usr/bin/memcached)
CV_TIMEOUT=300

cv_setup() {
  openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 2> /dev/null
}
MC=/usr/bin/memcached
mcd() {   # port [extra args...] -> a protected memcached in the background
  local p=$1; shift
  xb $MC -l 127.0.0.1 -p "$p" -U 0 -t 4 -c 1024 "$@"; eval "MC_$p=\$!"; cv_wait_port "$p"; }
mcstop() { local p; for p in "$@"; do eval "cv_exit \$MC_$p 30"; done; }   # after a TERM/USR1 sent by the scenario
mcterm() { local p; for p in "$@"; do eval "kill \$MC_$p"; done; mcstop "$@"; }
mc() { python3 -I "$CV_ROOT/cover/srv/mc.py" "$@"; }
mstat() { local p=$1; shift; printf 'stats %s\n' "$*" | mc text "$p" | grep -v '^>'; }   # p [stats group]

sc_text_meta() {
  mcd "$CV_PORT" -m 64; local P=$CV_PORT
  mc text $P <<'EOF'
set a 5 0 5
<data:hello>
get a
gets a
append a 0 0 6
<data: world>
prepend a 0 0 2
<data:>>>
get a
add a 0 0 1
<data:x>
replace nokey 0 0 1
<data:x>
cas a 0 0 3 999999
<data:new>
set n 0 0 2
<data:40>
incr n 2
decr n 50
incr a 1
touch a 100
gat 0 a n
delete n
delete n
get a n zz
ms m1 5 T0 F7
<data:meta1>
mg m1 v f t s k c
ma cnt N0 J13 v
ma cnt D5 v
ma cnt MD D3 v
md m1 q
mg m1 v
verbosity 1
version
flush_all
get a
EOF
  step "lru_crawler metadump (sorted, keys and sizes only)"
  mc text $P <<'EOF' | grep -v '^>'
set k1 0 0 3
<data:abc>
set k2 0 0 4
<data:abcd>
EOF
  printf 'lru_crawler metadump all\n' | mc text $P | grep -oE '^key=[^ ]+|size=[0-9]+' | paste - - | sort
  mstat $P settings | grep -E 'STAT (maxbytes|maxconns|num_threads|cas_enabled|item_size_max|chunk_size|growth_factor|evictions|lru_crawler|lru_maintainer) '
  mcterm $P; }
sc_binary() {
  mcd "$CV_PORT" -m 64 -B binary; local P=$CV_PORT
  mc binary $P
  mcterm $P; }
sc_tls() {
  mcd "$CV_PORT" -m 64 -Z -o ssl_chain_cert="$PWD/cert.pem",ssl_key="$PWD/key.pem" -l "notls:127.0.0.1:$CV_PORT2"
  local P=$CV_PORT; cv_wait_port "$CV_PORT2"
  printf 'set t 0 0 9\n<data:over-tls!>\nget t\nversion\n' | mc text $P --tls "$PWD/cert.pem" | sed -E 's/^VERSION 1\.6\..*/VERSION 1.6.x/'
  step "the same server, its plain listener"; printf 'get t\n' | mc text "$CV_PORT2"
  mstat "$CV_PORT2" | grep -oE 'STAT ssl_(handshake_errors|min_version|new_sessions) [^ ]+' | sed -E 's/(new_sessions) [0-9]+/\1 N/'
  mcterm $P; }
sc_extstore() {
  mcd "$CV_PORT" -m 64 -o ext_page_size=8,ext_wbuf_size=2,ext_threads=2,ext_item_size=64,ext_item_age=0,ext_max_frag=0.9,ext_path="$TMPDIR/ext:64m"
  local P=$CV_PORT i
  local pad; pad=$(head -c 1020 < /dev/zero | tr '\0' x)
  { for i in $(seq 1 400); do printf 'set e%d 0 0 1024\n<data:%04d%s>\n' $i $i "$pad"; done; } | mc text $P | grep -c STORED
  for i in $(seq 1 50); do mstat $P | grep -q 'STAT extstore_objects_written [1-9]' && break; sleep 0.2; done
  mstat $P | grep -oE 'STAT extstore_objects_written [0-9]+' | awk '{print ($3 > 0) ? "items written to extstore" : "nothing in extstore"}'
  printf 'get e1 e200 e400\n' | mc text $P | cut -c1-16
  mstat $P | grep -oE 'STAT (get_extstore|get_hits) [0-9]+' | awk '{print $2, ($3 > 0) ? "> 0" : "0"}'
  mcterm $P; }
sc_lru_slabs() {
  mcd "$CV_PORT" -m 8 -n 48 -f 1.25; local P=$CV_PORT i
  local v; v=$(head -c 4000 < /dev/zero | tr '\0' y)
  { for i in $(seq 1 3000); do printf 'set l%d 0 0 4000\n<data:%s>\n' $i "$v"; done; } | mc text $P | grep -c STORED
  mstat $P | grep -oE 'STAT (evictions|curr_items|total_items) [0-9]+' | awk '$2 == "evictions" {print "evictions", ($3 > 0) ? "happened" : "none"} $2 == "total_items" {print "total_items", $3} $2 == "curr_items" {print "curr_items below total", ($3 < 3000) ? "yes" : "no"}'
  printf 'get l3000\n' | mc text $P | cut -c1-24; printf 'get l1\n' | mc text $P
  mstat $P slabs | grep -oE 'STAT [0-9]+:chunk_size [0-9]+' | sort -u | head -3
  mcterm $P; }
sc_concurrent() {
  mcd "$CV_PORT" -m 128; local P=$CV_PORT
  mc load $P 8 500
  mstat $P | grep -oE 'STAT (curr_items|threads|total_items) [0-9]+'
  mcterm $P; }
