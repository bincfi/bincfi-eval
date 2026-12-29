#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# MariaDB sysbench (oltp_point_select, oltp_read_only, oltp_read_write) and memcached memcslap; original vs protected
# (snapshot), alternating, 3 rounds. Servers on CPUs 0-5, clients on 8-15.
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
export LUA_PATH="$R/usr/share/sysbench/?.lua;;"; P=~/bincfi-eval/perf; SB="taskset -c 8-15 $R/usr/bin/sysbench"; LUA=$R/usr/share/sysbench
for v in orig cfi; do D=/tmp/bc-mdb-$v; rm -rf $D; mkdir -p $D
  $R/usr/bin/mariadb-install-db --no-defaults --basedir=$R/usr --datadir=$D/data --auth-root-authentication-method=normal > $D/install.log 2>&1 || { echo "install failed $v"; tail -3 $D/install.log; }
done
start_mdb() { local v=$1 X; [ $v = orig ] && X=$R/usr/sbin/mariadbd || X=~/bincfi-eval/mdbcfi/usr/sbin/mariadbd
  taskset -c 0-5 $X --no-defaults --basedir=$R/usr --datadir=/tmp/bc-mdb-$v/data --socket=/tmp/bc-mdb-$v/s --port=29306 --bind-address=127.0.0.1 \
    --skip-grant-tables --innodb-buffer-pool-size=1G --innodb-flush-log-at-trx-commit=0 --lc-messages-dir=$R/usr/share/mariadb > /tmp/bc-mdb-$v/err.log 2>&1 &
  for i in $(seq 1 60); do $R/usr/bin/mariadb --no-defaults -S /tmp/bc-mdb-$v/s -e "select 1" >/dev/null 2>&1 && return 0; sleep 0.5; done; echo "start failed $v"; tail -5 /tmp/bc-mdb-$v/err.log; }
stop_mdb() { $R/usr/bin/mariadb-admin --no-defaults -S /tmp/bc-mdb-$1/s shutdown 2>/dev/null; sleep 2; }
O="--db-driver=mysql --mysql-socket=/tmp/bc-mdb-VAR/s --mysql-user=root --mysql-db=sb --tables=4 --table-size=100000"
for v in orig cfi; do start_mdb $v; $R/usr/bin/mariadb --no-defaults -S /tmp/bc-mdb-$v/s -e "create database sb"
  $SB $LUA/oltp_read_only.lua ${O//VAR/$v} --threads=8 prepare > /dev/null; stop_mdb $v; done
for round in 1 2 3; do for v in orig cfi; do start_mdb $v
  for t in oltp_point_select oltp_read_only oltp_read_write; do
    r=$($SB $LUA/$t.lua ${O//VAR/$v} --threads=16 --time=15 run 2>/dev/null | awk '/transactions:/{gsub(/\(/,"",$3); print $3}'); echo "$round $v mariadb-$t-tps $r"; done
  stop_mdb $v
  [ $v = orig ] && M=$R/usr/bin/memcached || M=~/bincfi-eval/work/memcached/memcached.cfi
  taskset -c 0-3 $M -p 29211 -U 0 -t 4 -m 512 -l 127.0.0.1 & MP=$!; sleep 0.5
  r=$(taskset -c 8-15 $R/usr/bin/memcslap --servers=127.0.0.1:29211 --concurrency=32 --execute-number=20000 --test=get 2>&1 | awk '/Time total/{print $3}'); echo "$round $v memcslap-seconds $r"
  kill $MP; wait $MP 2>/dev/null
done; done
