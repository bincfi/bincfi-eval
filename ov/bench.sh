#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/bench.sh VARIANT BENCH [perf] -- one round of one benchmark group, original OR protected (VARIANT=orig or a bce
# variant: m5d, ...). Same servers, configs, pinning and load generators as lib/perf.sh (bce perf), but every
# sub-benchmark also reports the server's CPU time (user, sys) over its load window, so overhead can be expressed
# per request. With "perf", each window is also sampled (perf record -e cpu-clock, user space only) into
# ov/runs/<VARIANT>/<sub>.data for ov/classify.py.
# Output lines: <sub> <metric> <value> user=<cpu s> sys=<cpu s> wall=<s>
# BENCH: nginx redis mdb pg py   (durations: nginx 1m, redis 1m, mdb 1.5m, pg 1m, py 1m)
set -u
VAR=$1 BENCH=$2 MODE=${3:-}
OV=$HOME/bincfi-eval/ov
BCV=$VAR; [ "$VAR" = orig ] && BCV=m5d     # paths of the protected binaries come from a real variant
source "$HOME/bincfi-eval/lib/variant.sh"; source "$EV/lib/suites.sh"; source "$EV/lib/perf.sh"   # perf.sh: PYCPU
PERF=$EV/tools/perf OUT=$OV/runs/$VAR; mkdir -p "$OUT"
DUR=${DUR:-10}
pick() { [ "$VAR" = orig ] && echo "$1" || echo "$2"; }   # pick ORIG CFI

# Load window around a command: CPU of the server's sessions before/after, optional perf attach.
# win SUB "SIDS" cmd... ; the command prints the metric value on stdout
win() { local sub=$1 sids=$2; shift 2; local a b pids pp="" t0 t1 v
  if [ "$MODE" = cnt ]; then wincnt "$sub" "$sids" "$@"; return; fi
  [ -n "${KSTAT:-}" ] && python3 -I "$OV/sessk.py" $sids > "$OUT/$BENCH-$sub.k0.json"
  read -r au as < <(python3 -I "$OV/sesscpu.py" $sids 2>/dev/null)
  if [ "$MODE" = perf ]; then pids=$(python3 -I "$OV/sesscpu.py" $sids 2>&1 >/dev/null)
    "$PERF" record -q -e cpu-clock -F 1999 -p "$pids" -o "$OUT/$BENCH-$sub.data" > "$OUT/$BENCH-$sub.perf.log" 2>&1 & pp=$!; sleep 0.5; fi
  t0=$(date +%s.%N); v=$("$@"); t1=$(date +%s.%N)
  [ -n "$pp" ] && { kill -INT $pp; wait $pp 2>/dev/null; }
  sleep ${SETTLE:-0.3}
  read -r bu bs < <(python3 -I "$OV/sesscpu.py" $sids 2>/dev/null)
  [ -n "${KSTAT:-}" ] && python3 -I "$OV/sessk.py" $sids > "$OUT/$BENCH-$sub.k1.json"
  printf '%s %s user=%.2f sys=%.2f wall=%.2f\n' "$sub" "$v" "$(echo "$bu - $au" | bc)" "$(echo "$bs - $as" | bc)" "$(echo "$t1 - $t0" | bc)"; }
sid_of() { ps -o sid= -p "$1" | tr -d ' '; }
# MODE=cnt (the "cnt" variant): counters of every process of the sessions, read CW0 s into the load and CW s later
# a counter snapshot of the pids (comma/space separated) into FILE: through ov/cntd.py when bench.sh runs under it
# (ptrace_scope=1: only an ancestor of the servers may read their memory), else cnt.py directly
cntsnap() { local out=$1; shift; local p="${*//,/ }"
  if [ -n "${CNTD_FIFO:-}" ]; then rm -f "$out" "$out.done"; echo "$out $p" > "$CNTD_FIFO"
    while [ ! -e "$out.done" ]; do sleep 0.02; done; rm -f "$out.done"
  else python3 -I "$OV/cnt.py" $p > "$out"; fi; }
wincnt() { local sub=$1 sids=$2; shift 2; local tmp lp p t0 t1; tmp=$(mktemp)
  "$@" > "$tmp" & lp=$!
  sleep "${CW0:-2}"; p=$(python3 -I "$OV/sesscpu.py" $sids 2>&1 >/dev/null)
  cntsnap "$OUT/$BENCH-$sub.c0.json" "$p"; t0=$(date +%s.%N)
  sleep "${CW:-4}"; p=$(python3 -I "$OV/sesscpu.py" $sids 2>&1 >/dev/null)
  cntsnap "$OUT/$BENCH-$sub.c1.json" "$p"; t1=$(date +%s.%N)
  wait $lp; echo "$sub $(cat "$tmp") cntwin=$(echo "$t1 - $t0" | bc)"; rm -f "$tmp"; }

wrk_rps() { taskset -c 8-13 "$R/usr/bin/wrk" -t4 -c64 -d${DUR}s "$@" | awk '/Requests\/sec/{print "rps", $2}'; }
b_nginx() { local D=$W/nginx/load X; X=$(pick "$ORIG_NGINX" "$NGINX_CFI")
  ( cd "$D" && rm -rf logs/* tmp/* && mkdir -p logs tmp && taskset -c 0-3 "$X" -p "$D" -c nginx.conf ); sleep 1
  local S; S=$(sid_of "$(cat "$D/logs/nginx.pid")")
  win small "$S" wrk_rps http://127.0.0.1:18080/small.txt
  win index "$S" wrk_rps http://127.0.0.1:18080/index.html
  win proxy "$S" wrk_rps "http://127.0.0.1:18080/proxy/api?x=1"
  win regex "$S" wrk_rps http://127.0.0.1:18080/re/abc/42
  win https "$S" wrk_rps https://127.0.0.1:18443/small.txt
  win gzip "$S" wrk_rps -H 'Accept-Encoding: gzip' http://127.0.0.1:18080/index.html
  kill -QUIT "$(cat "$D/logs/nginx.pid")"; sleep 2; }

rb() { taskset -c 8-11 "$ORIG_REDIS_BENCH" -p 29400 -q -c 50 --csv "$@" 2>/dev/null | tail -n +2 | tr -d '"' | awk -F, '{print "rps", $2}'; }
b_redis() { local T X; T=$(mktemp -d); X=$(pick "$ORIG_REDIS" "$REDIS_CFI")
  taskset -c 0 "$X" --port 29400 --save "" --appendonly no --dir "$T" --daemonize yes --logfile "$T/log" --pidfile "$T/pid"; sleep 0.7
  local S; S=$(sid_of "$(cat "$T/pid")")
  win set "$S" rb -n 1000000 -t set
  win get "$S" rb -n 1000000 -t get
  win incr "$S" rb -n 1000000 -t incr
  win lpush "$S" rb -n 1000000 -t lpush
  win lrange100 "$S" rb -n 300000 lrange mylist 0 99   # the list from lpush; -t lrange_100 would refill it inside the window
  win mset "$S" rb -n 500000 -t mset
  win getP16 "$S" rb -n 4000000 -P 16 -t get
  "$ORIG_REDIS_CLI" -p 29400 shutdown nosave > /dev/null 2>&1; sleep 0.5; rm -rf "$T"; }

b_mdb() { local LUA=$R/usr/share/sysbench v=$VAR X D=/tmp/ov-mdb-$VAR; X=$(pick "$ORIG_MDB" "$MDB_CFI")
  export LUA_PATH="$LUA/?.lua;;"
  local O="--db-driver=mysql --mysql-socket=$D/s --mysql-user=root --mysql-db=sb --tables=4 --table-size=100000"
  if [ ! -d "$D/data" ]; then mkdir -p "$D"
    "$R/usr/bin/mariadb-install-db" --no-defaults --basedir="$R/usr" --datadir="$D/data" --auth-root-authentication-method=normal > "$D/install.log" 2>&1; fi
  setsid taskset -c 0-5 "$X" --no-defaults --basedir="$R/usr" --datadir="$D/data" --socket="$D/s" --port=29306 --pid-file="$D/pid" \
      --bind-address=127.0.0.1 --skip-grant-tables --innodb-buffer-pool-size=1G --innodb-flush-log-at-trx-commit=0 --lc-messages-dir="$R/usr/share/mariadb" > "$D/err.log" 2>&1 < /dev/null &
  for _ in $(seq 1 60); do "$R/usr/bin/mariadb" --no-defaults -S "$D/s" -e "select 1" > /dev/null 2>&1 && break; sleep 0.5; done
  if ! "$R/usr/bin/mariadb" --no-defaults -S "$D/s" -e "use sb" > /dev/null 2>&1; then
    "$R/usr/bin/mariadb" --no-defaults -S "$D/s" -e "create database sb"
    taskset -c 8-15 "$R/usr/bin/sysbench" "$LUA/oltp_read_only.lua" $O --threads=8 prepare > /dev/null; fi
  local S; S=$(sid_of "$(cat "$D/pid")")
  local TH=16; [ "$MODE" = cnt ] && TH=1
  sb() { taskset -c 8-15 "$R/usr/bin/sysbench" "$LUA/$1.lua" $O --threads=$TH --time=${MDUR:-15} run 2>/dev/null | awk '/transactions:/{gsub(/\(/,"",$3); print "tps", $3}'; }
  win point "$S" sb oltp_point_select
  win ro "$S" sb oltp_read_only
  win rw "$S" sb oltp_read_write
  "$R/usr/bin/mariadb-admin" --no-defaults -S "$D/s" shutdown 2>/dev/null; sleep 2; }

b_pg() { local BIN tag=ov-$VAR P=55480 PB=$ORIG_PG_BIN; BIN=$(pick "$ORIG_PG_BIN" "$PG_CFI_BIN"); [ "$VAR" = orig ] || P=55481
  local S=/tmp/bce-pg-$tag.sock
  pg_start "$tag" $P "$BIN" || return 1
  local PM; PM=$(head -1 "/tmp/bce-pg-$tag/postmaster.pid"); taskset -a -p -c 0-5 "$PM" > /dev/null
  "$PB/psql" -X -q -h "$S" -p $P -U postgres -d postgres -c "create database bench" > /dev/null 2>&1
  "$PB/pgbench" -q -i -s 20 -h "$S" -p $P -U postgres bench > /dev/null 2>&1
  local SID; SID=$(sid_of "$PM")
  pgb() { taskset -c 8-15 "$PB/pgbench" "$@" -h "$S" -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print "tps", $3}'; }
  SETTLE=1 win select "$SID" pgb -S -c 16 -j 8 -T 15
  pgb_tpcb() { PGOPTIONS='-c synchronous_commit=off' pgb -c 16 -j 8 -T 15; }
  SETTLE=1 win tpcb "$SID" pgb_tpcb
  SETTLE=1 win connect "$SID" pgb -S -C -c 8 -j 4 -T 10
  pg_stop "$tag" $P "$BIN"; rm -rf "/tmp/bce-pg-$tag"*; }

# Python CPU: the composite script of lib/perf.sh, then its parts on their own (fib: the bytecode interpreter,
# json: _json C accelerator, re: _sre, sha: hashlib/OpenSSL), each a separate process.
PYPRE='import time,json,re,hashlib,sys
t=time.perf_counter()
'
PYPOST='
print(round(time.perf_counter()-t,3))'
PYP_fib='def fib(n): return n if n<2 else fib(n-1)+fib(n-2)
fib(32)'
PYP_json='d=[{"id":i,"name":"x"*20,"v":[1,2,3]} for i in range(20000)]
for _ in range(15): json.loads(json.dumps(d))'
PYP_re='r=re.compile(r"(\w+)@(\w+)\.com"); s="mail me at bob@example.com or alice@test.com "*2000
for _ in range(200): r.findall(s)'
PYP_sha='for i in range(600000): hashlib.sha256(b"%d" % i).digest()'
b_py() { local sub code
  for sub in all fib json re sha; do
    if [ $sub = all ]; then code=$PYCPU; else local n=PYP_$sub; code="$PYPRE${!n}$PYPOST"; fi
    py1 "$sub" "$code"
  done; }
py1() { local sub=$1 code=$2 o
  local cmd=(taskset -c 3 /usr/bin/python3.12 -c "$code")
  [ "$VAR" = orig ] || cmd=(taskset -c 3 "$LDR" /usr/bin/python3.12 -c "$code")
  if [ "$MODE" = perf ]; then cmd=("$PERF" record -q -e cpu-clock -F 1999 -o "$OUT/py-$sub.data" -- "${cmd[@]}"); fi
  if [ "$MODE" = cnt ]; then   # counters of the whole run, read while the process is stopped at its end
    ( unset LD_LIBRARY_PATH; exec "$LDR" /usr/bin/python3.12 -c "$code
import os, signal; os.kill(os.getpid(), signal.SIGSTOP)" > /dev/null ) & local pp=$!
    while [ "$(awk '{print $3}' /proc/$pp/stat 2>/dev/null)" != T ]; do sleep 0.05; done
    cntsnap "$OUT/py-$sub.c1.json" $pp; echo '{}' > "$OUT/py-$sub.c0.json"; kill -CONT $pp; wait $pp
    echo "$sub seconds 1 cntwin=1"; return; fi
  o=$( { unset LD_LIBRARY_PATH; /usr/bin/time -f "TIME %U %S %e" "${cmd[@]}"; } 2>&1 )
  local t; t=$(echo "$o" | grep -v TIME | grep -E '^[0-9.]+$' | tail -1)
  echo "$o" | awk -v s="$sub" -v t="$t" '/^TIME/{printf "%s seconds %s user=%s sys=%s wall=%s\n", s, t, $2, $3, $4}'; }

case $BENCH in nginx|redis|mdb|pg|py) "b_$BENCH";; *) echo "bench: nginx redis mdb pg py"; exit 2;; esac
