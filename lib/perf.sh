# SPDX-License-Identifier: BSD-2-Clause
# lib/perf.sh -- sourced by `bce perf` after lib/variant.sh and lib/suites.sh. Each perf_<name> prints lines
# "<round> <orig|cfi> <metric> <value>" (cfi = the variant under test), alternating original and protected
# runs in the same session so both see the same machine state. perf/summ.py turns them into medians + ratios.
# CPU pinning assumes >= 16 CPUs: servers on 0-5, load generators on 8-15. Same settings as the 2026-12-23 numbers
# (perf/*.sh are the scripts that produced those; these are the same benchmarks, variant-aware).
PERF_ALL="redis nginx mdbmc pg phppy startup"
# durations: redis 3m, nginx 5m, mdbmc 6m, pg 5m, phppy 5m, startup 1m (3 rounds; ROUNDS=1 for a quick plumbing check)
rss() { awk '/VmRSS/{print $2}' "/proc/$1/status" 2>/dev/null; }
pss() { awk '/^Pss:/{s+=$2} END{print s}' "/proc/$1/smaps_rollup" 2>/dev/null; }

perf_redis() {    # redis-benchmark: 6 commands x 300k requests, 50 clients; GET pipelined x16
  local T S v round; T=$(mktemp -d)
  for round in $(seq ${ROUNDS:-3}); do for v in orig cfi; do
    [ $v = orig ] && S=$ORIG_REDIS || S=$REDIS_CFI
    taskset -c 0 "$S" --port 29400 --save "" --appendonly no --dir "$T" --daemonize yes --logfile "$T/log"; sleep 0.5
    taskset -c 8-11 "$ORIG_REDIS_BENCH" -p 29400 -q -n 300000 -c 50 -t set,get,incr,lpush,lrange_100,mset --csv 2>/dev/null | tail -n +2 | tr -d '"' | awk -F, -v r=$round -v v=$v '{print r, v, "redis-"$1"-rps", $2}'
    taskset -c 8-11 "$ORIG_REDIS_BENCH" -p 29400 -q -n 1000000 -c 50 -P 16 -t get --csv 2>/dev/null | tail -n +2 | tr -d '"' | awk -F, -v r=$round -v v=$v '{print r, v, "redis-GET_P16-rps", $2}'
    "$ORIG_REDIS_CLI" -p 29400 shutdown nosave > /dev/null 2>&1; sleep 0.5
  done; done; rm -rf "$T"; }

perf_nginx() {    # wrk 4 threads x 64 connections x 8 s: static small/index, proxy (keepalive upstream), regex location, TLS, gzip
  local D=$W/nginx/load WRK="taskset -c 8-13 $R/usr/bin/wrk" X v round r
  for round in $(seq ${ROUNDS:-3}); do for v in orig cfi; do
    [ $v = orig ] && X=$ORIG_NGINX || X=$NGINX_CFI
    ( cd "$D" && rm -rf logs/* tmp/* && mkdir -p logs tmp && taskset -c 0-3 "$X" -p "$D" -c nginx.conf ); sleep 1
    for t in "small http://127.0.0.1:18080/small.txt" "index http://127.0.0.1:18080/index.html" "proxy http://127.0.0.1:18080/proxy/api?x=1" \
             "regex http://127.0.0.1:18080/re/abc/42" "https https://127.0.0.1:18443/small.txt"; do
      set -- $t; r=$($WRK -t4 -c64 -d8s "$2" | awk '/Requests\/sec/{print $2}'); echo "$round $v nginx-$1-rps $r"
    done
    r=$($WRK -t4 -c64 -d8s -H 'Accept-Encoding: gzip' http://127.0.0.1:18080/index.html | awk '/Requests\/sec/{print $2}'); echo "$round $v nginx-gzip-rps $r"
    kill -QUIT "$(cat "$D/logs/nginx.pid")"; sleep 2
  done; done; }

perf_mdbmc() {    # MariaDB sysbench point_select/read_only/read_write (16 thr, 15 s, 4x100k rows); memcached memcslap get x20000x32
  local LUA=$R/usr/share/sysbench SB="taskset -c 8-15 $R/usr/bin/sysbench" v round t r M MP
  export LUA_PATH="$LUA/?.lua;;"
  for v in orig cfi; do local D=/tmp/bce-perf-mdb-$v; rm -rf "$D"; mkdir -p "$D"
    "$R/usr/bin/mariadb-install-db" --no-defaults --basedir="$R/usr" --datadir="$D/data" --auth-root-authentication-method=normal > "$D/install.log" 2>&1 || { echo "# install failed $v"; tail -3 "$D/install.log"; }
  done
  _mdb_start() { local X; [ "$1" = orig ] && X=$ORIG_MDB || X=$MDB_CFI
    taskset -c 0-5 "$X" --no-defaults --basedir="$R/usr" --datadir="/tmp/bce-perf-mdb-$1/data" --socket="/tmp/bce-perf-mdb-$1/s" --port=29306 \
      --bind-address=127.0.0.1 --skip-grant-tables --innodb-buffer-pool-size=1G --innodb-flush-log-at-trx-commit=0 --lc-messages-dir="$R/usr/share/mariadb" > "/tmp/bce-perf-mdb-$1/err.log" 2>&1 &
    for _ in $(seq 1 60); do "$R/usr/bin/mariadb" --no-defaults -S "/tmp/bce-perf-mdb-$1/s" -e "select 1" > /dev/null 2>&1 && return 0; sleep 0.5; done
    echo "# mariadb start failed $1"; tail -5 "/tmp/bce-perf-mdb-$1/err.log"; }
  _mdb_stop() { "$R/usr/bin/mariadb-admin" --no-defaults -S "/tmp/bce-perf-mdb-$1/s" shutdown 2>/dev/null; sleep 2; }
  local O="--db-driver=mysql --mysql-socket=/tmp/bce-perf-mdb-VAR/s --mysql-user=root --mysql-db=sb --tables=4 --table-size=100000"
  for v in orig cfi; do _mdb_start $v; "$R/usr/bin/mariadb" --no-defaults -S "/tmp/bce-perf-mdb-$v/s" -e "create database sb"
    $SB "$LUA/oltp_read_only.lua" ${O//VAR/$v} --threads=8 prepare > /dev/null; _mdb_stop $v; done
  for round in $(seq ${ROUNDS:-3}); do for v in orig cfi; do _mdb_start $v
    for t in oltp_point_select oltp_read_only oltp_read_write; do
      r=$($SB "$LUA/$t.lua" ${O//VAR/$v} --threads=16 --time=15 run 2>/dev/null | awk '/transactions:/{gsub(/\(/,"",$3); print $3}'); echo "$round $v mariadb-$t-tps $r"; done
    _mdb_stop $v
    [ $v = orig ] && M=$ORIG_MEMCACHED || M=$MEMCACHED_CFI
    taskset -c 0-3 "$M" -p 29211 -U 0 -t 4 -m 512 -l 127.0.0.1 & MP=$!; sleep 0.5
    r=$(taskset -c 8-15 "$R/usr/bin/memcslap" --servers=127.0.0.1:29211 --concurrency=32 --execute-number=20000 --test=get 2>&1 | awk '/Time total/{print $3}'); echo "$round $v memcslap-seconds $r"
    kill $MP; wait $MP 2>/dev/null
  done; done; rm -rf /tmp/bce-perf-mdb-orig /tmp/bce-perf-mdb-cfi; }

perf_pg() {       # pgbench scale 20: select-only (16 clients), tpcb-like (synchronous_commit=off), connect-per-transaction
  local PB=$ORIG_PG_BIN v round r P
  pg_start "$BCV-perf-orig" 55470 "$ORIG_PG_BIN" || return 1; pg_start "$BCV-perf-cfi" 55471 "$PG_CFI_BIN" || return 1
  for v in orig cfi; do P=$([ $v = orig ] && echo 55470 || echo 55471); local S=/tmp/bce-pg-$BCV-perf-$v.sock
    taskset -p -c 0-5 "$(head -1 "/tmp/bce-pg-$BCV-perf-$v/postmaster.pid")" > /dev/null
    "$PB/psql" -X -q -h "$S" -p $P -U postgres -d postgres -c "create database bench" > /dev/null 2>&1
    "$PB/pgbench" -q -i -s 20 -h "$S" -p $P -U postgres bench > /dev/null 2>&1
    echo "1 $v rss-kB-postmaster $(rss "$(head -1 "/tmp/bce-pg-$BCV-perf-$v/postmaster.pid")")"
  done
  for round in $(seq ${ROUNDS:-3}); do for v in orig cfi; do P=$([ $v = orig ] && echo 55470 || echo 55471); local S=/tmp/bce-pg-$BCV-perf-$v.sock
    r=$(taskset -c 8-15 "$PB/pgbench" -S -c 16 -j 8 -T 15 -h "$S" -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v pg-select-only-tps $r"
    r=$(PGOPTIONS='-c synchronous_commit=off' taskset -c 8-15 "$PB/pgbench" -c 16 -j 8 -T 15 -h "$S" -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v pg-tpcb-like-tps $r"
    r=$(taskset -c 8-15 "$PB/pgbench" -S -C -c 8 -j 4 -T 10 -h "$S" -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v pg-connect-per-txn-tps $r"
  done; done
  pg_stop "$BCV-perf-orig" 55470 "$ORIG_PG_BIN"; pg_stop "$BCV-perf-cfi" 55471 "$PG_CFI_BIN"
  rm -rf "/tmp/bce-pg-$BCV-perf-orig"* "/tmp/bce-pg-$BCV-perf-cfi"*; }

PYCPU='import time,json,re,hashlib
t=time.perf_counter()
def fib(n): return n if n<2 else fib(n-1)+fib(n-2)
fib(25)
d=[{"id":i,"name":"x"*20,"v":[1,2,3]} for i in range(20000)]
for _ in range(5): json.loads(json.dumps(d))
r=re.compile(r"(\w+)@(\w+)\.com"); s="mail me at bob@example.com or alice@test.com "*2000
for _ in range(20): r.findall(s)
for i in range(200000): hashlib.sha256(b"%d" % i).digest()
print(round(time.perf_counter()-t,3))'
perf_phppy() {    # PHP Zend/bench.php; Apache+PHP-FPM (wrk); FastAPI /ping and /work (wrk); Python CPU mix; idle RSS/PSS
  local WRK="taskset -c 8-13 $R/usr/bin/wrk" ZB=$W/php/php-8.3.6/Zend/bench.php v round r PHP AP UV
  apache_start "$BCV/perf-orig" 28080 28443 "$ORIG_APACHE" "$ORIG_FPM" || return 1
  apache_start "$BCV/perf-cfi" 28081 28444 "$APACHE_CFI" "$FPM_CFI" || return 1
  pyapp_start "$BCV/perf-orig" 27080 "$W/py/venv/bin/python" || return 1
  pyapp_cmd; pyapp_start "$BCV/perf-cfi" 27081 "${PYAPP[@]}" || return 1
  for v in orig cfi; do local D=$EV/runs/$BCV/perf-$v
    echo "1 $v rss-kB-apache-parent $(rss "$(cat "$D/apache/run/httpd.pid")")"
    local wpid; wpid=$(pgrep -P "$(cat "$D/apache/run/fpm.pid")" | head -1); echo "1 $v pss-kB-fpm-worker $(pss "$wpid")"
  done
  for round in $(seq ${ROUNDS:-3}); do for v in orig cfi; do
    if [ $v = orig ]; then PHP=$ORIG_PHP AP=28080 UV=27080; else PHP=$PHP_CFI AP=28081 UV=27081; fi
    r=$(taskset -c 2 "$PHP" -n "$ZB" 2>/dev/null | awk '/^Total/{print $2}'); echo "$round $v php-zend-bench-seconds $r"
    r=$($WRK -t4 -c32 -d8s "http://127.0.0.1:$AP/app/" | awk '/Requests\/sec/{print $2}'); echo "$round $v apache-fpm-php-rps $r"
    r=$($WRK -t4 -c32 -d8s "http://127.0.0.1:$UV/ping" | awk '/Requests\/sec/{print $2}'); echo "$round $v fastapi-ping-rps $r"
    r=$($WRK -t4 -c32 -d8s "http://127.0.0.1:$UV/work?n=50" | awk '/Requests\/sec/{print $2}'); echo "$round $v fastapi-work-rps $r"
    if [ $v = orig ]; then r=$(unset LD_LIBRARY_PATH; taskset -c 3 /usr/bin/python3.12 -c "$PYCPU" 2>/dev/null | tail -1)
    else r=$(unset LD_LIBRARY_PATH; taskset -c 3 "$B" run --loader "$LDR" --store "$BINCFI_STORE" /usr/bin/python3.12 -c "$PYCPU" 2>/dev/null | tail -1); fi
    echo "$round $v python-cpu-seconds $r"
  done; done
  apache_stop "$BCV/perf-orig"; apache_stop "$BCV/perf-cfi"; pyapp_stop "$BCV/perf-orig"; pyapp_stop "$BCV/perf-cfi"; }

perf_startup() {  # mean of 20 starts; idle redis RSS/PSS; store size
  t20() { local s; s=$(date +%s.%N); for _ in $(seq 20); do "$@" > /dev/null 2>&1; done; echo "scale=2; ($(date +%s.%N) - $s) * 1000 / 20" | bc; }
  echo "1 orig startup-ms-python $(unset LD_LIBRARY_PATH; t20 /usr/bin/python3.12 -c pass)"
  echo "1 cfi startup-ms-python $(unset LD_LIBRARY_PATH; t20 "$B" run --loader "$LDR" --store "$BINCFI_STORE" /usr/bin/python3.12 -c pass)"
  echo "# cfi startup-ms-python via the loader directly (no bincfi CLI): $(unset LD_LIBRARY_PATH; t20 "$LDR" /usr/bin/python3.12 -c pass)"
  echo "1 orig startup-ms-php $(t20 "$ORIG_PHP" -n -r '')";       echo "1 cfi startup-ms-php $(t20 "$PHP_CFI" -n -r '')"
  echo "1 orig startup-ms-redis $(t20 "$ORIG_REDIS" --version)";  echo "1 cfi startup-ms-redis $(t20 "$REDIS_CFI" --version)"
  echo "1 orig startup-ms-nginx $(t20 "$ORIG_NGINX" -v)";         echo "1 cfi startup-ms-nginx $(t20 "$NGINX_CFI" -v)"
  local T p; T=$(mktemp -d)
  "$ORIG_REDIS" --port 29401 --save "" --daemonize yes --dir "$T" --logfile "$T/a" --pidfile "$T/a.pid"
  "$REDIS_CFI" --port 29402 --save "" --daemonize yes --dir "$T" --logfile "$T/b" --pidfile "$T/b.pid"; sleep 1
  p=$(cat "$T/a.pid"); echo "1 orig rss-kB-redis-idle $(rss $p)"; echo "1 orig pss-kB-redis-idle $(pss $p)"
  p=$(cat "$T/b.pid"); echo "1 cfi rss-kB-redis-idle $(rss $p)";  echo "1 cfi pss-kB-redis-idle $(pss $p)"
  "$ORIG_REDIS_CLI" -p 29401 shutdown nosave > /dev/null 2>&1; "$ORIG_REDIS_CLI" -p 29402 shutdown nosave > /dev/null 2>&1; rm -rf "$T"
  echo "# store size: $(du -sh "$BINCFI_STORE" | cut -f1) ($BINCFI_STORE)"; }
