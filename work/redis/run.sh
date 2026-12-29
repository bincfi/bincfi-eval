#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: run.sh <tree> <logfile> [extra runtest args]
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
export TCL_LIBRARY=$R/usr/share/tcltk/tcl8.6
mkdir -p $EV/work/redis/bin; ln -sf $R/usr/bin/tclsh8.6 $EV/work/redis/bin/tclsh8.6
export PATH=$EV/work/redis/bin:$PATH
T=$1; L=$2; shift 2
cd $EV/work/redis/$T
./runtest --clients 16 --timeout 1200 "$@" > $EV/work/redis/$L 2>&1
echo "exit $?" >> $EV/work/redis/$L
