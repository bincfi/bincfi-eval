#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: start.sh <orig|cfi>   (starts php-fpm + apache2 for that variant)
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W=$EV/work/apache; v=$1
if [ $v = cfi ]; then FPM=$EV/work/php/php-fpm.cfi; HTTPD=$W/apache2.cfi; else FPM=$R/usr/sbin/php-fpm8.3; HTTPD=$R/usr/sbin/apache2; fi
nohup $FPM -n -c $W/conf/php.ini -y $W/conf/fpm-$v.conf > $W/logs/$v/fpm.out 2>&1 &
sleep 1
$HTTPD -f $W/conf/httpd-$v.conf -k start
