#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C03: HAProxy (Ubuntu build: USE_PCRE2=1 USE_PCRE2_JIT=1) cannot load any config that contains a regex.
# HAProxy JIT-compiles every regex at parse time with pcre2_jit_compile(); PCRE2 asks for executable
# memory; binCFI denies it (EACCES); HAProxy treats "regex jit compilation failed" as a fatal config error.
source ~/bincfi-eval/repros/common.sh
cat > $T/h.cfg <<'EOC'
global
  log stderr local0 warning
defaults
  mode http
  timeout client 5s
  timeout server 5s
  timeout connect 2s
frontend fe
  bind 127.0.0.1:29280
  acl is_api path_reg ^/api/v[0-9]+/
  http-request return status 200 content-type text/plain string "api\n" if is_api
  http-request return status 200 content-type text/plain string "other\n"
EOC
hdr "original: config check";  $R/usr/sbin/haproxy -c -f $T/h.cfg 2>&1 | tail -2; echo "rc=$?"
hdr "protected (deny): config check"; $HAPROXY_CFI -c -f $T/h.cfg 2>&1 | tail -4
hdr "protected (warn): config check"; BINCFI_UNINSTRUMENTED=warn $HAPROXY_CFI -c -f $T/h.cfg 2>&1 | tail -3; echo "exit status: ${PIPESTATUS[0]}"
hdr "protected (warn): serve one request that evaluates the regex"
BINCFI_UNINSTRUMENTED=warn $HAPROXY_CFI -f $T/h.cfg -db > $T/warn.log 2>&1 & HP=$!; sleep 1
curl -s -m 3 http://127.0.0.1:29280/api/v1/users; echo "curl rc=$?"; wait $HP; echo "haproxy exit status: $? (139 = SIGSEGV)"; grep -v "^\[NOTICE\]" $T/warn.log | head -3
hdr "same config with the regex replaced by a prefix match (path_beg) under protection"
sed 's#path_reg ^/api/v\[0-9\]+/#path_beg /api/v#' $T/h.cfg > $T/h2.cfg; $HAPROXY_CFI -c -f $T/h2.cfg 2>&1 | tail -1
