#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# PHP CPU (Zend/bench.php), PHP-FPM behind Apache (running stacks 28080 orig / 28081 protected),
# FastAPI/uvicorn (running 27080 orig / 27081 protected), Python CPU micro-benchmarks. Snapshot build.
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
WRK="taskset -c 8-13 $R/usr/bin/wrk"; ZB=~/bincfi-eval/work/php/php-8.3.6/Zend/bench.php
PYB='import time,json,re,hashlib
t=time.perf_counter()
def fib(n): return n if n<2 else fib(n-1)+fib(n-2)
fib(25)
d=[{"id":i,"name":"x"*20,"v":[1,2,3]} for i in range(20000)]
for _ in range(5): json.loads(json.dumps(d))
r=re.compile(r"(\w+)@(\w+)\.com"); s="mail me at bob@example.com or alice@test.com "*2000
for _ in range(20): r.findall(s)
for i in range(200000): hashlib.sha256(b"%d" % i).digest()
print(round(time.perf_counter()-t,3))'
for round in 1 2 3; do for v in orig cfi; do
  if [ $v = orig ]; then PHP=$R/usr/bin/php8.3; AP=28080; UV=27080; PY="/usr/bin/python3.12"; else PHP=~/bincfi-eval/work/php/php.cfi; AP=28081; UV=27081; PY="$B run --loader $LDR --store $BINCFI_STORE /usr/bin/python3.12"; fi
  r=$(taskset -c 2 $PHP -n $ZB 2>/dev/null | awk '/^Total/{print $2}'); echo "$round $v php-zend-bench-seconds $r"
  r=$($WRK -t4 -c32 -d8s http://127.0.0.1:$AP/app/ | awk '/Requests\/sec/{print $2}'); echo "$round $v apache-fpm-php-rps $r"
  r=$($WRK -t4 -c32 -d8s http://127.0.0.1:$UV/ping | awk '/Requests\/sec/{print $2}'); echo "$round $v fastapi-ping-rps $r"
  r=$($WRK -t4 -c32 -d8s "http://127.0.0.1:$UV/work?n=50" | awk '/Requests\/sec/{print $2}'); echo "$round $v fastapi-work-rps $r"
  r=$(taskset -c 3 $PY -c "$PYB" 2>/dev/null | tail -1); echo "$round $v python-cpu-seconds $r"
done; done
