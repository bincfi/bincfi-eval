#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Builds the TIP variant of every protected binary the repros use, with the tip's own loader
# (~/bce-lt -> ~/bincfi-eval/loader-tip/ld-bincfi.so, made by the tip's `bincfi install-loader --dest`)
# and its own store (~/bincfi-eval/store-tip). Usage: setup-tip.sh [light|heavy|all]
source ~/bincfi-eval/env.sh
export B=$EV/tip/.venv/bin/bincfi LDR=$HOME/bce-lt BINCFI_STORE=$EV/store-tip
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
C=$EV/cfi-tip; mkdir -p $C $BINCFI_STORE; cd $C
tm() { /usr/bin/time -f "  %C: %e s, peak %M KB" "$@" 2>&1 | grep -E "peak|failed|rror" | sed "s#$EV#~#g"; }
rw() { tm $B rewrite --loader $LDR --store $BINCFI_STORE "$1" -o "$2" --prewarm -q "${@:3}"; }
pw() { tm $B prewarm --loader $LDR --store $BINCFI_STORE "$@"; }
light() {
  mkdir -p $C/nginx; rw $R/usr/sbin/nginx $C/nginx/nginx
  ls $R/usr/lib/php/20230831/*.so > $C/php-ext.manifest
  rw $R/usr/bin/php8.3 $C/php.cfi; pw --manifest gconv --manifest $C/php-ext.manifest $C/php.cfi
  P=$C/pg/usr/lib/postgresql/16; mkdir -p $P/bin $C/pg/usr/share
  ln -sfn $R/usr/lib/postgresql/16/lib $P/lib; ln -sfn $R/usr/share/postgresql $C/pg/usr/share/postgresql
  for f in $R/usr/lib/postgresql/16/bin/*; do $B rewrite --loader $LDR --store $BINCFI_STORE $f -o $P/bin/$(basename $f) -q; done
  ls $R/usr/lib/postgresql/16/lib/*.so | grep -v llvmjit > $C/pg.manifest   # libLLVM: documented known gap
  pw --manifest $C/pg.manifest $P/bin/postgres
  rw $R/usr/sbin/haproxy $C/haproxy.cfi
  rw $R/usr/bin/redis-server $C/redis-server.cfi
  ls $R/usr/lib/x86_64-linux-gnu/varnish/vmods/*.so > $C/vmods.manifest
  rw $R/usr/sbin/varnishd $C/varnishd.cfi; pw --manifest $C/vmods.manifest $C/varnishd.cfi
  pw --manifest python3 --manifest $EV/work/py/venv.manifest /usr/bin/python3.12
}
heavy() {
  rw $R/usr/bin/node $C/node.cfi
  pw $R/usr/lib/jvm/java-21-openjdk-amd64/bin/java
}
case ${1:-all} in light) light;; heavy) heavy;; all) light; heavy;; esac
