#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: run.sh <orig|cfi> <log> [regrtest args]
source ~/bincfi-eval/env.sh; unset LD_LIBRARY_PATH
V=$1; L=$EV/work/cpython/$2; shift 2
export PYTHONPATH=$EV/pyt
T=/tmp/cpyt-$V; rm -rf $T; mkdir -p $T; cd $T
if [ $V = cfi ]; then PY="$B run --loader $LDR --store $BINCFI_STORE /usr/bin/python3.12"; else PY=/usr/bin/python3.12; fi
$PY -m test -j8 --timeout 900 -w "$@" > $L 2>&1
echo "exit $?" >> $L
