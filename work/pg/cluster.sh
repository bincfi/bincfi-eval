#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: cluster.sh <bindir-name: bin|bin-cfi> <datadir> <port>
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
if [ "$1" = cfi ]; then BIN=$EV/pgcfi/usr/lib/postgresql/16/bin; else BIN=$R/usr/lib/postgresql/16/bin; fi; D=$2; PORT=$3
rm -rf $D; mkdir -p $D.sock
$BIN/initdb -D $D --no-locale -E UTF8 -U postgres > $D.initdb.log 2>&1 || { echo INITDB FAILED; tail $D.initdb.log; exit 1; }
cat >> $D/postgresql.conf <<EOC
port = $PORT
unix_socket_directories = '$D.sock'
listen_addresses = ''
max_connections = 200
shared_buffers = 512MB
max_prepared_transactions = 20
max_worker_processes = 16
max_parallel_workers_per_gather = 4
jit = off
EOC
$BIN/pg_ctl -D $D -l $D.log -w start > /dev/null || { echo START FAILED; tail $D.log; exit 1; }
echo started
