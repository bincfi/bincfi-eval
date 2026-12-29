#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C14: Varnish translates VCL to C, compiles it with the system cc into vgc.so, and dlopen()s it
# (in a test subprocess first, then in the cache child). That .so is new code produced at run time,
# never in the store: deny -> exit 127 -> "VCL compilation failed" -> varnishd refuses to start.
# warn -> the original vgc.so calls into rewritten libvarnish/libc -> SIGSEGV.
source ~/bincfi-eval/repros/common.sh
cat > $T/default.vcl <<'EOC'
vcl 4.1;
backend default { .host = "127.0.0.1"; .port = "9"; }
sub vcl_recv { return (synth(200, "ok")); }
EOC
run() {  # $1=label $2=varnishd $3=port [env]
  mkdir -p $T/$1; env $4 $2 -n $T/$1 -a 127.0.0.1:$3 -T 127.0.0.1:$(($3+100)) -f $T/default.vcl -s malloc,16m \
     -p vmod_path=$R/usr/lib/x86_64-linux-gnu/varnish/vmods -P $T/$1/pid > $T/$1.out 2>&1
  echo "varnishd exit: $?"; grep -vE "^\s*$" $T/$1.out | head -8
  [ -f $T/$1/pid ] && { sleep 1; echo "curl: $(curl -s -m 2 -o /dev/null -w '%{http_code}' http://127.0.0.1:$3/)"; kill $(cat $T/$1/pid); }
}
hdr original;         run orig $R/usr/sbin/varnishd 29680
hdr "protected deny"; run cfi  $VARNISH_CFI 29681
hdr "protected warn"; run cfiw $VARNISH_CFI 29682 BINCFI_UNINSTRUMENTED=warn
