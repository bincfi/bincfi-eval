#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: mtr.sh <orig|cfi> <logname> [mtr args]
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
if [ "$1" = cfi ]; then T=$EV/mdbcfi/usr/share/mysql/mysql-test; else T=$R/usr/share/mysql/mysql-test; fi
V=/tmp/mtrv-$1; rm -rf $V
L=$EV/work/mariadb/$2; shift 2
cd $T && perl ./mariadb-test-run.pl --vardir=$V --force --max-test-fail=0 --retry=0 --parallel=10 "$@" > $L 2>&1
echo "exit $?" >> $L
