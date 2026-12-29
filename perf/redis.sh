#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# redis-benchmark, original vs protected (snapshot), alternating, 3 rounds. Server on CPU 0, client on 8-11.
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
T=$(mktemp -d); trap 'rm -rf $T' EXIT
for round in 1 2 3; do for v in orig cfi; do
  [ $v = orig ] && S=$R/usr/bin/redis-server || S=~/bincfi-eval/work/redis/redis-server.cfi
  taskset -c 0 $S --port 29400 --save "" --appendonly no --dir $T --daemonize yes --logfile $T/log; sleep 0.5
  taskset -c 8-11 $R/usr/bin/redis-benchmark -p 29400 -q -n 300000 -c 50 -t set,get,incr,lpush,lrange_100,mset --csv 2>/dev/null | tail -n +2 | tr -d '"' | awk -F, -v r=$round -v v=$v '{print r, v, $1, $2}'
  taskset -c 8-11 $R/usr/bin/redis-benchmark -p 29400 -q -n 1000000 -c 50 -P 16 -t get --csv 2>/dev/null | tail -n +2 | tr -d '"' | awk -F, -v r=$round -v v=$v '{print r, v, "GET_P16", $2}'
  $R/usr/bin/redis-cli -p 29400 shutdown nosave > /dev/null 2>&1; sleep 0.5
done; done
