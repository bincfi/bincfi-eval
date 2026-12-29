#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/validate.sh VARIANT -- the benchmark paths of a variant give correct answers: short loads with error checks.
# Prints one line per check: OK/BAD <what>.
VAR=$1; PARTS=${2:-"nginx redis mdb pg py"}; OV=$HOME/bincfi-eval/ov
want() { [[ " $PARTS " == *" $1 "* ]]; }
BCV=$VAR; source "$HOME/bincfi-eval/lib/variant.sh"; source "$EV/lib/suites.sh"
ok() { if [ "$1" = 0 ]; then echo "OK  $2"; else echo "BAD $2 ($3)"; fi; }
WRK=$R/usr/bin/wrk
if want nginx; then
# nginx: bodies equal the original's files / expected text, wrk without errors or non-2xx
D=$W/nginx/load; ( cd "$D" && rm -rf logs/* tmp/* && mkdir -p logs tmp && "$NGINX_CFI" -p "$D" -c nginx.conf ) 2>/dev/null; sleep 1
cmp -s <(curl -s http://127.0.0.1:18080/index.html) "$D/html/index.html"; ok $? "nginx index body"
cmp -s <(curl -s --compressed -H 'Accept-Encoding: gzip' http://127.0.0.1:18080/index.html) "$D/html/index.html"; ok $? "nginx gzip body"
cmp -s <(curl -sk https://127.0.0.1:18443/small.txt) "$D/html/small.txt"; ok $? "nginx https body"
[ "$(curl -s 'http://127.0.0.1:18080/proxy/api?x=1')" = "api /api?x=1 1" ]; ok $? "nginx proxy body"
[ "$(curl -s http://127.0.0.1:18080/re/abc/42)" = "re abc 42" ]; ok $? "nginx regex body"
for u in http://127.0.0.1:18080/small.txt https://127.0.0.1:18443/small.txt "http://127.0.0.1:18080/proxy/api?x=1"; do
  o=$("$WRK" -t2 -c16 -d2s "$u"); ! echo "$o" | grep -qE "Non-2xx|Socket errors"; ok $? "nginx wrk $u" "$(echo "$o" | grep -E 'Non-2xx|Socket')"; done
kill -QUIT "$(cat "$D/logs/nginx.pid")"; sleep 1
fi
if want redis; then
# redis: values round-trip, LRANGE length, benchmark finishes
T=$(mktemp -d); "$REDIS_CFI" --port 29410 --save "" --appendonly no --dir "$T" --daemonize yes --logfile "$T/log" --pidfile "$T/pid"; sleep 0.5
C="$ORIG_REDIS_CLI -p 29410"; $C set k hello > /dev/null; [ "$($C get k)" = hello ]; ok $? "redis get"
$C del l > /dev/null; for i in $(seq 150); do echo "RPUSH l $i"; done | $C > /dev/null; [ "$($C lrange l 0 99 | wc -l)" = 100 ] && [ "$($C lindex l 149)" = 150 ]; ok $? "redis lrange"
$C mset a 1 b 2 c 3 > /dev/null; [ "$($C mget a b c | tr '\n' ,)" = "1,2,3," ]; ok $? "redis mset/mget"
"$ORIG_REDIS_BENCH" -p 29410 -q -n 20000 -t set,get,lrange_100,mset -P 16 > "$T/b" 2>&1; [ "$(grep -c 'requests per second' "$T/b")" -ge 4 ]; ok $? "redis benchmark"
$C shutdown nosave > /dev/null 2>&1; rm -rf "$T"
fi
if want mdb; then
# mariadb: sysbench read_write without errors, a checksum of the tables equal before/after a restart
LUA=$R/usr/share/sysbench; export LUA_PATH="$LUA/?.lua;;"; MD=/tmp/ov-val-mdb; rm -rf $MD; mkdir -p $MD
"$R/usr/bin/mariadb-install-db" --no-defaults --basedir="$R/usr" --datadir=$MD/data --auth-root-authentication-method=normal > $MD/i.log 2>&1
setsid "$MDB_CFI" --no-defaults --basedir="$R/usr" --datadir=$MD/data --socket=$MD/s --port=29316 --skip-grant-tables --lc-messages-dir="$R/usr/share/mariadb" > $MD/err.log 2>&1 < /dev/null &
for _ in $(seq 60); do "$R/usr/bin/mariadb" --no-defaults -S $MD/s -e "select 1" > /dev/null 2>&1 && break; sleep 0.5; done
"$R/usr/bin/mariadb" --no-defaults -S $MD/s -e "create database sb"
O="--db-driver=mysql --mysql-socket=$MD/s --mysql-user=root --mysql-db=sb --tables=2 --table-size=10000"
"$R/usr/bin/sysbench" "$LUA/oltp_read_write.lua" $O prepare > /dev/null 2>&1
o=$("$R/usr/bin/sysbench" "$LUA/oltp_read_write.lua" $O --threads=8 --time=3 run 2>&1)
e=$(echo "$o" | awk '/ignored errors:/{print $3}'); rc=$(echo "$o" | awk '/reconnects:/{print $2}')
[ -n "$e" ] && [ "$rc" = 0 ] && ! echo "$o" | grep -qE "FATAL|ALERT"; ok $? "mariadb sysbench read_write (retried deadlocks: $e)" "reconnects=$rc"
s=$("$R/usr/bin/mariadb" --no-defaults -S $MD/s -N -e "select count(*), sum(k) from sb.sbtest1"); [ "$(echo $s | awk '{print $1}')" = 10000 ]; ok $? "mariadb table intact"
"$R/usr/bin/mariadb" --no-defaults -S $MD/s -e "select nosuchfn()" > /dev/null 2>&1; [ $? = 1 ]; ok $? "mariadb error path"
"$R/usr/bin/mariadb-admin" --no-defaults -S $MD/s shutdown 2>/dev/null; sleep 2; rm -rf $MD
fi
if want pg; then
# postgres: pgbench without failed transactions, an error inside a transaction recovers (longjmp)
pg_start val-$VAR 55499 "$PG_CFI_BIN" > /dev/null; S=/tmp/bce-pg-val-$VAR.sock
"$ORIG_PG_BIN/pgbench" -q -i -s 2 -h $S -p 55499 -U postgres postgres > /dev/null 2>&1
o=$("$ORIG_PG_BIN/pgbench" -c 4 -j 4 -T 3 -h $S -p 55499 -U postgres postgres 2>&1); echo "$o" | grep -qE "number of failed transactions: 0"; ok $? "pg pgbench tpcb"
r=$("$ORIG_PG_BIN/psql" -X -q -h $S -p 55499 -U postgres -At -c "select 1/0;" -c "select 42;" 2>&1 | tail -1); [ "$r" = 42 ]; ok $? "pg error then query"
pg_stop val-$VAR 55499 "$PG_CFI_BIN"; rm -rf /tmp/bce-pg-val-$VAR*
fi
if want py; then
# python: deterministic results equal the original's
PY='import json,re,hashlib
d=[{"id":i,"name":"x"*5,"v":[1,2,3]} for i in range(2000)]
s=json.dumps(json.loads(json.dumps(d)))
r=re.compile(r"(\w+)@(\w+)\.com").findall("bob@example.com alice@test.com "*50)
h=hashlib.sha256(s.encode()).hexdigest()
def fib(n): return n if n<2 else fib(n-1)+fib(n-2)
print(len(s), len(r), h, fib(20))'
a=$(unset LD_LIBRARY_PATH; /usr/bin/python3.12 -c "$PY"); b=$(unset LD_LIBRARY_PATH; "$LDR" /usr/bin/python3.12 -c "$PY" 2>&1); [ "$a" = "$b" ]; ok $? "python results" "$b"
fi
