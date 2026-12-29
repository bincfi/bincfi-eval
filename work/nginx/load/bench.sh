#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: bench.sh <nginx-binary> <tag>
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W="$R/usr/bin/wrk"
D=~/bincfi-eval/work/nginx/load; cd $D; rm -rf logs/* tmp/*; mkdir -p logs tmp
"$1" -p $D -c nginx.conf || { echo START FAILED; exit 1; }
sleep 1
P=$(cat logs/nginx.pid)
echo "== $2 master $P"; grep -c "/store/f7" /proc/$P/maps | sed 's/^/store mappings in master: /'
# correctness checks
for u in /small.txt /index.html /big.bin /proxy/api?x=1 /cached/api?x=2 /re/abc/42; do
  a=$(curl -s http://127.0.0.1:18080$u | md5sum | cut -c1-8); b=$(curl -sk https://127.0.0.1:18443$u | md5sum | cut -c1-8)
  g=$(curl -s --compressed -H 'Accept-Encoding: gzip' http://127.0.0.1:18080$u | md5sum | cut -c1-8)
  h2=$(curl -sk --http2 https://127.0.0.1:18443$u | md5sum | cut -c1-8)
  echo "check $u http=$a https=$b gzip=$g h2=$h2"
done
for t in "/small.txt" "/index.html" "/proxy/api?x=1" "/re/abc/42"; do
  echo "wrk http $t: $($W -t4 -c64 -d10s http://127.0.0.1:18080$t | grep -E 'Requests/sec|Non-2xx|errors' | tr '\n' ' ')"
done
echo "wrk https small: $($W -t4 -c64 -d10s https://127.0.0.1:18443/small.txt | grep -E 'Requests/sec|Non-2xx|errors' | tr '\n' ' ')"
echo "wrk gzip index: $($W -t4 -c64 -d10s -H 'Accept-Encoding: gzip' http://127.0.0.1:18080/index.html | grep -E 'Requests/sec|Non-2xx|errors' | tr '\n' ' ')"
echo "wrk big: $($W -t2 -c8 -d10s http://127.0.0.1:18080/big.bin | grep -E 'Requests/sec|Transfer|errors' | tr '\n' ' ')"
# reload under load
$W -t2 -c32 -d12s http://127.0.0.1:18080/proxy/api > logs/wrk-reload.txt &
for i in 1 2 3 4 5; do sleep 2; kill -HUP $P; done; wait
echo "reload under load: $(grep -E 'Requests/sec|Non-2xx|errors' logs/wrk-reload.txt | tr '\n' ' ')"
kill -USR1 $P; sleep 0.5
# binary upgrade under load
$W -t2 -c32 -d8s http://127.0.0.1:18080/small.txt > logs/wrk-up.txt &
sleep 1; kill -USR2 $P; sleep 2; NP=$(cat logs/nginx.pid); echo "upgrade: old $P new $NP"; kill -WINCH $P; sleep 1; kill -QUIT $P; wait
echo "upgrade under load: $(grep -E 'Requests/sec|Non-2xx|errors' logs/wrk-up.txt | tr '\n' ' ')"
echo "new master store mappings: $(grep -c "/store/f7" /proc/$NP/maps 2>/dev/null)"
curl -s http://127.0.0.1:18080/re/after/1
kill -QUIT $NP; sleep 2
echo "error.log signals/crashes:"; grep -E "signal|crit|alert|emerg|abort|CFI|binCFI" logs/error.log | grep -v "SIGIO\|SIGCHLD\|signal process started\|reconfiguring\|reopening\|gracefully\|exited with code 0\|received from" | head -20
