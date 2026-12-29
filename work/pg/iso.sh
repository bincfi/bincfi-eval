#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
if [ "$1" = cfi ]; then BIN=$EV/pgcfi/usr/lib/postgresql/16/bin; else BIN=$R/usr/lib/postgresql/16/bin; fi
W=$EV/work/pg; S=$W/postgresql-16.16/src/test/isolation; O=$W/iso-$1; rm -rf $O; mkdir -p $O
cd $S
./pg_isolation_regress --inputdir=$S --outputdir=$O --bindir=$BIN --host=$W/data-$1.sock --port=$2 --user=postgres --schedule=$S/isolation_schedule > $O/summary.txt 2>&1
echo "exit $?" >> $O/summary.txt
