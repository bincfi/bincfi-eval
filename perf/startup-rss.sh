#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Start-up latency (20 runs each) and resident memory of idle servers; original vs protected (snapshot).
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
t20() { local s=$(date +%s.%N); for i in $(seq 20); do "$@" > /dev/null 2>&1; done; echo "scale=1; ($(date +%s.%N) - $s) * 1000 / 20" | bc; }
echo "startup-ms python3.12 -c pass:  orig $(t20 /usr/bin/python3.12 -c pass)  cfi $(t20 $B run --loader $LDR --store $BINCFI_STORE /usr/bin/python3.12 -c pass)  cfi-direct-loader $(t20 $LDR /usr/bin/python3.12 -c pass)"
echo "startup-ms php -r '':           orig $(t20 $R/usr/bin/php8.3 -n -r '')  cfi $(t20 ~/bincfi-eval/work/php/php.cfi -n -r '')"
echo "startup-ms redis-server -v:     orig $(t20 $R/usr/bin/redis-server --version)  cfi $(t20 ~/bincfi-eval/work/redis/redis-server.cfi --version)"
echo "startup-ms nginx -v:            orig $(t20 ~/bincfi-eval/work/nginx/bin-orig/nginx -v)  cfi $(t20 ~/bincfi-eval/work/nginx/bin-cfi/nginx -v)"
rss() { awk '/VmRSS/{print $2}' /proc/$1/status; }
pss() { awk '/^Pss:/{s+=$2} END{print s}' /proc/$1/smaps_rollup 2>/dev/null; }
T=$(mktemp -d)
$R/usr/bin/redis-server --port 29401 --save "" --daemonize yes --dir $T --logfile $T/a; ~/bincfi-eval/work/redis/redis-server.cfi --port 29402 --save "" --daemonize yes --dir $T --logfile $T/b; sleep 1
echo "rss-kB redis-server idle: orig $(rss $(pgrep -f 'redis-server.*29401')) cfi $(rss $(pgrep -f 'redis-server.cfi.*29402'))  (PSS orig $(pss $(pgrep -f 'redis-server.*29401')) cfi $(pss $(pgrep -f 'redis-server.cfi.*29402')))"
$R/usr/bin/redis-cli -p 29401 shutdown nosave >/dev/null 2>&1; $R/usr/bin/redis-cli -p 29402 shutdown nosave >/dev/null 2>&1
for v in orig cfi; do p=$(head -1 ~/bincfi-eval/work/pg/data-$v/postmaster.pid); echo "rss-kB postgres postmaster ($v): $(rss $p)  PSS $(pss $p)"; done
for v in orig cfi; do p=$(cat ~/bincfi-eval/work/apache/run/$v/httpd.pid); echo "rss-kB apache parent ($v): $(rss $p)  PSS $(pss $p)"; c=$(pgrep -P $(cat ~/bincfi-eval/work/apache/run/$v/fpm.pid) | head -1); echo "rss-kB php-fpm worker ($v): $(rss $c)  PSS $(pss $c)"; done
for port in 27080 27081; do m=$(pgrep -f "port $port" | head -1); c=$(pgrep -P $m | tail -1); echo "rss-kB uvicorn worker (port $port): $(rss $c)  PSS $(pss $c)"; done
du -sh $BINCFI_STORE | sed 's/^/store size (snapshot): /'; du -sh $EV/store-tip | sed 's/^/store size (tip): /'
rm -rf $T
