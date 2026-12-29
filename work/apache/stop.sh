#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
source ~/bincfi-eval/env.sh; export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W=$EV/work/apache; v=$1
[ -f $W/run/$v/httpd.pid ] && kill $(cat $W/run/$v/httpd.pid); [ -f $W/run/$v/fpm.pid ] && kill $(cat $W/run/$v/fpm.pid); sleep 1
