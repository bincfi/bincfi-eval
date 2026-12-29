#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C01: nginx binary upgrade (SIGUSR2) crashes the new master under binCFI.
# nginx re-execs itself on USR2 with an environment it builds itself (only TZ + "NGINX=<fds>" + vars
# named by `env` directives), so BINCFI_STORE / BINCFI_UNINSTRUMENTED / HOME are dropped.
source ~/bincfi-eval/repros/common.sh
run() {  # $1=label $2=nginx binary $3=extra main-context directives
  local d=$T/$1; mkdir -p $d/logs
  cat > $d/nginx.conf <<EOC
daemon on; master_process on; worker_processes 1;
pid $d/nginx.pid; error_log $d/logs/error.log notice;
$3
events {}
http { access_log off; client_body_temp_path $d/tmp1; proxy_temp_path $d/tmp2; fastcgi_temp_path $d/tmp3; uwsgi_temp_path $d/tmp4; scgi_temp_path $d/tmp5; server { listen 127.0.0.1:$4; location / { return 200 "ok\n"; } } }
EOC
  $2 -p $d -c $d/nginx.conf || { echo "start failed"; return; }
  sleep 1; local old=$(cat $d/nginx.pid)
  kill -USR2 $old; sleep 2
  if [ -f $d/nginx.pid.oldbin ] && [ -f $d/nginx.pid ] && kill -0 $(cat $d/nginx.pid) 2>/dev/null; then
       echo "$1: USR2 upgrade OK (old master $old, new master $(cat $d/nginx.pid))"
  else echo "$1: USR2 upgrade FAILED"; fi
  grep -E "signal|exited|binCFI" $d/logs/error.log | sed 's/^.*\[/[/' | tail -3
  kill -QUIT $(cat $d/nginx.pid 2>/dev/null) $(cat $d/nginx.pid.oldbin 2>/dev/null) $old 2>/dev/null; sleep 1
}
hdr original;                     run orig $W/nginx/bin-orig/nginx "" 29180
hdr "protected (rewritten nginx)"; run cfi  $NGINX_CFI  "" 29181
hdr "protected + 'env BINCFI_STORE; env BINCFI_UNINSTRUMENTED;' (workaround)"
run cfi-env $NGINX_CFI "env BINCFI_STORE; env BINCFI_UNINSTRUMENTED;" 29182
