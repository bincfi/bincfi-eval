#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
cd $EV/work/memcached/tree-$1
prove -j 8 t/ > $EV/work/memcached/$1.log 2>&1; echo "exit $?" >> $EV/work/memcached/$1.log
