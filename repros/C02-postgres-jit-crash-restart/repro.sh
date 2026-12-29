#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C02: PostgreSQL 16 with its default jit=on. The first query above jit_above_cost dlopen()s llvmjit.so
# (-> libLLVM-17, 123 MB) in the backend. It is not in the store; deny mode turns the dlopen into
# exit_group(127). The postmaster treats an abnormal backend exit as a crash: it kills every other
# session and runs crash recovery.
source ~/bincfi-eval/repros/common.sh
run() {  # $1=label $2=bindir $3=port
  local D=$T/$1; mkdir -p $D.sock
  $2/initdb -D $D --no-locale -E UTF8 -U postgres > $D.initdb.log 2>&1 || { echo initdb failed; return; }
  printf "port=$3\nunix_socket_directories='$D.sock'\nlisten_addresses=''\n" >> $D/postgresql.conf
  $2/pg_ctl -D $D -l $D.log -w start > /dev/null
  P="$2/psql -X -q -h $D.sock -p $3 -U postgres -d postgres"
  echo "jit setting: $($P -Atc 'show jit')"
  # session A: an innocent long-running session
  ( $P -Atc "select pg_sleep(4); select 'session A finished normally'" 2>&1 | sed 's/^/  [A] /' ) &
  sleep 1
  # session B: any query whose cost exceeds jit_above_cost (100000 by default; forced low here)
  $P -Atc "set jit_above_cost=0; select sum(x) from generate_series(1,1000) x" 2>&1 | sed 's/^/  [B] /'
  wait
  local t0=$(date +%s.%N) n=0
  until $P -Atc "select 1" >/dev/null 2>&1; do sleep 0.5; n=$((n+1)); [ $n -gt 400 ] && break; done
  echo "  new connections accepted again after $(echo "$(date +%s.%N) - $t0" | bc | cut -c1-5) s"
  grep -E "terminated by|exit code|crash|binCFI|all server processes terminated|database system is ready" $D.log | sed 's/^[0-9: .-]*[A-Z]* *//' | sed 's/^/  [log] /' | head -8
  $2/pg_ctl -D $D -w stop -m fast > /dev/null
}
hdr original;  run orig $R/usr/lib/postgresql/16/bin 29432
hdr protected; run cfi  $PG_CFI_BIN 29433
