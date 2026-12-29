#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# nginx throughput, original vs protected (snapshot), alternating, 3 rounds. Server on CPUs 0-3, wrk on 8-13.
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
D=~/bincfi-eval/work/nginx/load; WRK="taskset -c 8-13 $R/usr/bin/wrk"
for round in 1 2 3; do for v in orig cfi; do
  cd $D; rm -rf logs/* tmp/*; mkdir -p logs tmp
  taskset -c 0-3 ~/bincfi-eval/work/nginx/bin-$v/nginx -p $D -c nginx.conf; sleep 1
  for t in "small http://127.0.0.1:18080/small.txt" "index http://127.0.0.1:18080/index.html" "proxy http://127.0.0.1:18080/proxy/api?x=1" \
           "regex http://127.0.0.1:18080/re/abc/42" "https https://127.0.0.1:18443/small.txt"; do
    set -- $t; r=$($WRK -t4 -c64 -d8s $2 | awk '/Requests\/sec/{print $2}'); echo "$round $v $1 $r"
  done
  r=$($WRK -t4 -c64 -d8s -H 'Accept-Encoding: gzip' http://127.0.0.1:18080/index.html | awk '/Requests\/sec/{print $2}'); echo "$round $v gzip $r"
  kill -QUIT $(cat logs/nginx.pid); sleep 2
done; done
