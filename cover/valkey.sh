# SPDX-License-Identifier: BSD-2-Clause
# cover/valkey.sh -- Valkey 7.2 (the BSD-licensed fork of Redis; Ubuntu's valkey-server and valkey-tools): every data
# type, Lua scripting and functions (the embedded Lua 5.1 with cjson, cmsgpack, bit, struct), transactions, pub/sub,
# streams with consumer groups, RDB and AOF persistence across restarts with valkey-check-rdb/-aof (valkey-server is
# a link to valkey-check-rdb: one binary that acts on argv[0]), primary-replica replication, a three-node cluster created by valkey-cli, ACL users, TLS
# (OpenSSL), and valkey-benchmark. Servers and valkey-cli run protected; some steps use the original cli against a
# protected server. Logs go to $TMPDIR (they hold pids and times).
K=${K:-valkey}   # the product: cover/redis.sh sets K=redis and reuses these scenarios (same commands, same layout)
CV_PROGS=(/usr/bin/$K-server /usr/bin/$K-cli /usr/bin/$K-benchmark /usr/bin/$K-check-aof)
CV_TIMEOUT=600

cv_setup() {
  openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 2> /dev/null
  cp cert.pem ca.pem
}
V=/usr/bin/$K-server
vs() {   # port [extra args...] -> a protected server in the background, in its own directory d<port>
  local p=$1; shift; mkdir -p "d$p"
  xb $V --port "$p" --bind 127.0.0.1 --dir "$PWD/d$p" --save '' --appendonly no --logfile "$TMPDIR/v$p.log" --protected-mode no "$@"
  eval "VS_$p=\$!"; cv_wait_port "$p"; }
vstop() { local p; for p in "$@"; do $K-cli -p "$p" shutdown nosave > /dev/null 2>&1; eval "cv_stop \$VS_$p"; done; }
cli() { local p=$1; shift; x $K-cli -p "$p" "$@"; }     # protected client
ocli() { local p=$1; shift; $K-cli -p "$p" "$@"; }      # original client
aclsort() {   # ACL LIST with each user's +command rules sorted: Redis 7.0 prints them in hash-table order
  awk '{ n = 0; o = ""; for (i = 1; i <= NF; i++) if ($i ~ /^\+/) p[++n] = $i; else o = o (o == "" ? "" : " ") $i
         for (i = 2; i <= n; i++) for (j = i; j > 1 && p[j - 1] > p[j]; j--) { t = p[j]; p[j] = p[j - 1]; p[j - 1] = t }
         for (i = 1; i <= n; i++) o = o " " p[i]; print o }'; }

sc_datatypes() {
  vs "$CV_PORT"; local P=$CV_PORT
  cli $P set s hello; cli $P append s ' world'; cli $P get s; cli $P incrby n 41; cli $P incrbyfloat f 2.5; cli $P setrange s 0 J; cli $P getrange s 0 4
  cli $P rpush l a b c d e; cli $P lrange l 0 -1; cli $P lmove l l2 left right; cli $P linsert l before c X; cli $P lrange l 0 -1
  cli $P hset h f1 v1 f2 v2 f3 3; cli $P hincrby h f3 4; cli $P hgetall h; cli $P hrandfield h 0
  cli $P sadd s1 a b c d; cli $P sadd s2 c d e; cli $P sinter s1 s2 | sort; cli $P sunion s1 s2 | sort; cli $P sdiff s1 s2 | sort; cli $P smismember s1 a z
  cli $P zadd z 1 one 2 two 3 three 10 ten; cli $P zrange z 0 -1 withscores; cli $P zrangebyscore z 2 '(10'; cli $P zincrby z 5 one; cli $P zrank z one; cli $P zunionstore zu 2 z z weights 1 2; cli $P zrange zu 0 -1 withscores
  cli $P setbit b 7 1; cli $P setbit b 100 1; cli $P bitcount b; cli $P bitpos b 1; cli $P bitfield bf set u8 0 200 incrby u8 0 100 get u8 0
  cli $P pfadd hll $(seq 1 1000); cli $P pfcount hll
  cli $P geoadd g 13.361389 38.115556 Palermo 15.087269 37.502669 Catania 2.3522 48.8566 Paris; cli $P geodist g Palermo Catania km; cli $P geosearch g fromlonlat 15 37 byradius 200 km asc withdist
  cli $P set e 1 px 100000; cli $P ttl e; cli $P persist e; cli $P ttl e; cli $P object encoding l; cli $P type z; cli $P dbsize; cli $P keys '*' | sort
  cli $P copy h h2; cli $P rename h2 h3; cli $P lcs s s; cli $P object freq s 2>&1
  vstop $P; }
sc_lua_functions() {
  vs "$CV_PORT"; local P=$CV_PORT
  cli $P eval "return {1, 2, {3, 'x'}, redis.call('set', KEYS[1], ARGV[1]), redis.call('get', KEYS[1])}" 1 k v
  cli $P eval "return cjson.encode({a = {1, 2, 3}, b = 'x'})" 0; cli $P eval "return cjson.decode(ARGV[1]).list[2]" 0 '{"list":[10,20,30]}'
  cli $P eval "return cmsgpack.unpack(cmsgpack.pack({1, 2, 'three'}))" 0; cli $P eval "return bit.band(0xff0, 0x0ff) .. ' ' .. bit.tohex(65535)" 0
  cli $P eval "return struct.unpack('>I2', struct.pack('>I2', 513))" 0; cli $P eval "local s = 0 for i = 1, 1000000 do s = s + i end return s" 0
  cli $P eval "return redis.pcall('incr', 'notanumber_' .. KEYS[1])" 1 x; cli $P set str text; cli $P eval "return redis.pcall('incr', 'str')" 0
  cli $P eval "error('boom')" 0 2>&1 | sed 's/user_script:[0-9]*/user_script:N/'; local sha; sha=$(ocli $P script load "return ARGV[1] .. '!'")
  cli $P evalsha "$sha" 0 hi; cli $P script exists "$sha" 0000000000000000000000000000000000000000
  printf '%s\n' '#!lua name=mylib' 'local function hset_ts(keys, args) return redis.call("hset", keys[1], "v", args[1]) end' \
    'redis.register_function("hset_v", hset_ts)' 'redis.register_function{function_name="ro_get", callback=function(k) return redis.call("hget", k[1], "v") end, flags={"no-writes"}}' > lib.lua
  cli $P -x function load < lib.lua; cli $P fcall hset_v 1 fh 99; cli $P fcall_ro ro_get 1 fh; cli $P function list | grep -E 'library_name|name|mylib|hset_v|ro_get' | sort
  vstop $P; }
sc_transactions_pubsub_streams() {
  vs "$CV_PORT"; local P=$CV_PORT
  printf 'MULTI\nSET a 1\nINCR a\nLPUSH q x\nEXEC\nWATCH a\nMULTI\nINCR a\nDISCARD\n' | cli $P
  xb $K-cli -p $P subscribe news > sub.out; local S=$!; sleep 0.5
  cli $P publish news one; cli $P publish news two; cli $P pubsub numsub news; sleep 0.3; cv_stop $S; cat sub.out
  local i; for i in 1 2 3 4 5; do cli $P xadd st "1000-$i" item "$i" > /dev/null; done
  cli $P xlen st; cli $P xrange st - + count 2; cli $P xgroup create st g 0; cli $P xreadgroup group g c1 count 3 streams st '>'
  cli $P xack st g 1000-1 1000-2; cli $P xpending st g; cli $P xautoclaim st g c2 0 0-0 count 5 justid; cli $P xinfo groups st | grep -vE 'lag|entries-read' ; cli $P xtrim st maxlen 2; cli $P xlen st
  cli $P blpop emptyq 0.2; cli $P lpush q2 v; cli $P brpop q2 1
  vstop $P; }
sc_persistence() {
  vs "$CV_PORT" --save 60 1 --appendonly yes --appendfsync always; local P=$CV_PORT
  local i; for i in $(seq 1 2000); do echo "SET key:$i value-$i"; done | ocli $P > /dev/null
  cli $P hset obj a 1 b 2; cli $P zadd zs 1 a 2 b; cli $P save; cli $P bgrewriteaof; sleep 1; cli $P dbsize; vstop $P
  step "check-rdb and check-aof (the server binary under another argv[0])"
  x /usr/bin/$K-check-rdb "d$P/dump.rdb" 2>&1 | grep -oE 'RDB looks OK|Checking RDB file.*|[0-9]+ keys read' | sed 's/[0-9]\+ keys read/N keys read/'
  local m; m=$(ls d$P/appendonlydir/*.manifest 2> /dev/null | head -1); x /usr/bin/$K-check-aof "$m" 2>&1 | grep -oE 'is valid|RESP AOF|AOF analyzed' | sort -u
  step "restart from RDB+AOF"; vs "$CV_PORT" --appendonly yes; cli $P dbsize; cli $P get key:1999; cli $P hgetall obj; cli $P zrange zs 0 -1; vstop $P
  rm -rf "d$P"; }
sc_replication() {
  vs "$CV_PORT"; vs "$CV_PORT2" --replicaof 127.0.0.1 "$CV_PORT"; local P=$CV_PORT R=$CV_PORT2 i
  for i in $(seq 1 30); do ocli $R info replication | grep -q 'master_link_status:up' && break; sleep 0.2; done; ocli $R info replication | grep -E 'role|master_link_status'
  for i in $(seq 1 500); do echo "RPUSH lst $i"; done | ocli $P > /dev/null; cli $P set ka va; cli $P wait 1 2000; cli $R llen lst; cli $R get ka
  cli $R set nope x 2>&1; cli $P replicaof no one > /dev/null; cli $R replicaof no one; cli $R set now writable; cli $R get now
  vstop $P $R; rm -rf "d$P" "d$R"; }   # the replica's RDB holds the random replication id
freeport() {   # a free port whose cluster bus port (+10000) is free too
  local p; while :; do p=$(shuf -i 20000-55000 -n 1); ss -Htan "( sport = :$p or sport = :$((p + 10000)) )" | grep -q . || { echo "$p"; return; }; done; }
sc_cluster() {   # three primaries; ports chosen at run time (nothing printed depends on them), directories n1..n3
  local ports=() i p
  for i in 1 2 3; do p=$(freeport); ports+=("$p"); mkdir -p "n$i"
    xb $V --port "$p" --bind 127.0.0.1 --dir "$PWD/n$i" --save '' --appendonly no --logfile "$TMPDIR/n$i.log" --protected-mode no \
      --cluster-enabled yes --cluster-config-file "$PWD/n$i/nodes.conf" --cluster-node-timeout 2000; eval "VS_$p=\$!"; cv_wait_port "$p"; done
  x $K-cli --cluster create $(for p in "${ports[@]}"; do printf '127.0.0.1:%s ' $p; done) --cluster-replicas 0 --cluster-yes 2>&1 \
    | grep -oE '\[OK\] All [0-9]+ slots covered|>>> Performing hash slots allocation on [0-9]+ nodes|Master\[[0-9]\] -> Slots [0-9]+ - [0-9]+'
  # every node must agree on the slot owners before keys are written: cluster_state:ok on one node is not enough (a
  # key written while another node's view is stale can land on a node that no longer owns its slot)
  for i in $(seq 1 60); do ocli ${ports[0]} --cluster check 127.0.0.1:${ports[0]} 2>/dev/null | grep -q 'All nodes agree about slots configuration' \
    && [ "$(ocli ${ports[2]} cluster info | tr -d '\r' | sed -n 's/cluster_state://p')" = ok ] && break; sleep 0.25; done
  ocli ${ports[0]} cluster info | tr -d '\r' | grep -E 'cluster_state|slots_assigned|known_nodes|cluster_size'
  for i in a b c d e f g h; do x $K-cli -c -p ${ports[0]} set "user:$i" "$i" > /dev/null; done
  for i in a b c d e f g h; do x $K-cli -c -p ${ports[2]} get "user:$i"; done; x $K-cli -c -p ${ports[1]} cluster keyslot user:a
  vstop "${ports[@]}"; rm -rf n1 n2 n3; }
sc_acl_tls() {
  vs "$CV_PORT" --tls-port "$CV_PORT2" --tls-cert-file "$PWD/cert.pem" --tls-key-file "$PWD/key.pem" --tls-ca-cert-file "$PWD/ca.pem" --tls-auth-clients no
  local P=$CV_PORT T=$CV_PORT2; cv_wait_port "$T"
  cli $P acl setuser alice on '>s3cret' '~app:*' '+get' '+set' '+ping'; cli $P acl list | sed 's/#[0-9a-f]\{64\}/#HASH/' | aclsort
  x $K-cli -p $P --user alice --pass s3cret --no-auth-warning set app:1 x; x $K-cli -p $P --user alice --pass s3cret --no-auth-warning get app:1
  x $K-cli -p $P --user alice --pass s3cret --no-auth-warning set other 1 2>&1; x $K-cli -p $P --user alice --pass wrong --no-auth-warning ping 2>&1
  step "TLS"; x $K-cli --tls --cacert ca.pem -p $T ping; x $K-cli --tls --cacert ca.pem -p $T set tk tlsvalue; $K-cli --tls --cacert ca.pem -p $T get tk
  echo | openssl s_client -connect "127.0.0.1:$T" -CAfile ca.pem 2>/dev/null | grep -oE '^New, TLSv1\.[0-9]|Verify return code: .*' | sort -u   # not "Protocol :": printed only when a session ticket arrives in time (2 of 40)
  vstop $P; }
sc_benchmark() {
  vs "$CV_PORT"; local P=$CV_PORT
  x $K-benchmark -p $P -n 20000 -c 20 -q -t set,get,incr,lpush,rpop,sadd,hset,zadd,mset,lrange_100 2>&1 | tr '\r' '\n' | grep -oE '^[A-Z_]+[^:]*: ' | sort -u
  x $K-benchmark -p $P -n 5000 -P 16 -q -t set,get 2>&1 | tr '\r' '\n' | grep -oE '^[A-Z]+: ' | sort -u
  cli $P dbsize | awk '{print ($1 > 0) ? "keys written" : "no keys"}'; vstop $P; }
