#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: run-tests.sh <nginx-binary> <outfile>
source ~/bincfi-eval/env.sh
M=$R/usr/lib/nginx/modules
export PERL5LIB=$R/usr/share/perl5:$R/usr/lib/x86_64-linux-gnu/perl5/5.38
export TEST_NGINX_BINARY="$1"
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
cd ~/bincfi-eval/work/nginx/nginx-tests
prove -j 10 --timer . > "$EV/work/nginx/$2" 2>&1
echo "exit $?" >> "$EV/work/nginx/$2"
