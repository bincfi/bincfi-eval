#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: start.sh <orig|cfi>   (starts php-fpm + apache2 for that variant)
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W=$EV/work/apache; v=$1
if [ $v = cfi ]; then FPM=$EV/work/php/php-fpm.cfi; HTTPD=$W/apache2.cfi; else FPM=$R/usr/sbin/php-fpm8.3; HTTPD=$R/usr/sbin/apache2; fi
C=$W/run/$v; mkdir -p $C $W/logs/$v   # the confs hold @EV@ for the eval root: rendered here
for f in php.ini fpm-$v.conf httpd-$v.conf; do sed "s#@EV@#$EV#g" $W/conf/$f > $C/$f; done
nohup $FPM -n -c $C/php.ini -y $C/fpm-$v.conf > $W/logs/$v/fpm.out 2>&1 &
sleep 1
$HTTPD -f $C/httpd-$v.conf -k start
