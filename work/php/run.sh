#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: run.sh <orig|cfi> dirs...
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
W=$EV/work/php; V=$1; shift
if [ $V = cfi ]; then X=$W/php.cfi; else X=$R/usr/bin/php8.3; fi
E=$R/usr/lib/php/20230831
export TEST_PHP_EXECUTABLE=$X NO_INTERACTION=1 REPORT_EXIT_STATUS=1 SKIP_ONLINE_TESTS=1 SKIP_SLOW_TESTS=1
cd $W/php-8.3.6
$R/usr/bin/php8.3 -n run-tests.php -n -p $X -j16 -q --no-progress -d extension_dir=$E $(for e in ctype iconv posix tokenizer sockets calendar exif fileinfo ftp gettext pdo phar shmop sysvmsg sysvsem sysvshm; do echo -d extension=$e; done) -d zend_extension=opcache "$@" > $W/$V.log 2>&1
echo "exit $?" >> $W/$V.log
