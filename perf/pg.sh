#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# pgbench on the two running clusters (jit=off): data-orig (55432, original) and data-cfi (55433, protected).
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
PB=$R/usr/lib/postgresql/16/bin; W=~/bincfi-eval/work/pg
for v in orig cfi; do P=$([ $v = orig ] && echo 55432 || echo 55433)
  taskset -p -c 0-5 $(head -1 $W/data-$v/postmaster.pid) > /dev/null
  $PB/psql -X -q -h $W/data-$v.sock -p $P -U postgres -d postgres -c "drop database if exists bench" -c "create database bench" 2>&1 | grep -v NOTICE
  $PB/pgbench -q -i -s 20 -h $W/data-$v.sock -p $P -U postgres bench > /dev/null 2>&1
done
for round in 1 2 3; do for v in orig cfi; do P=$([ $v = orig ] && echo 55432 || echo 55433)
  r=$(taskset -c 8-15 $PB/pgbench -S -c 16 -j 8 -T 15 -h $W/data-$v.sock -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v select-only $r"
  r=$(PGOPTIONS='-c synchronous_commit=off' taskset -c 8-15 $PB/pgbench -c 16 -j 8 -T 15 -h $W/data-$v.sock -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v tpcb-like $r"
  r=$(taskset -c 8-15 $PB/pgbench -S -C -c 8 -j 4 -T 10 -h $W/data-$v.sock -p $P -U postgres bench 2>/dev/null | awk '/^tps/{print $3}'); echo "$round $v connect-per-txn $r"
done; done
