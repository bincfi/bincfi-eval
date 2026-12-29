#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W=$EV/work/haproxy
if [ "$1" = cfi ]; then export HAPROXY_PROGRAM=$W/haproxy.cfi; else export HAPROXY_PROGRAM=$R/usr/sbin/haproxy; fi
export VTEST_PROGRAM=$W/VTest/vtest TMPDIR=/tmp/hreg-$1; rm -rf $TMPDIR; mkdir -p $TMPDIR
cd $W/haproxy-2.8.30
sh scripts/run-regtests.sh --j 8 --keep-logs reg-tests > $W/$1.log 2>&1; echo "exit $?" >> $W/$1.log
