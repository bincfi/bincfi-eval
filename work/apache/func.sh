#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# usage: func.sh <port> <sslport>  -> prints md5 per request (normalized)
P=$1; S=$2; U=http://127.0.0.1:$P; US=https://127.0.0.1:$S
req() { local name=$1; shift; printf "%-22s " "$name"; curl -s "$@" | sed -E 's/"pid":[0-9]+/"pid":X/; s/Server uptime.*//' | md5sum | cut -c1-12; }
code() { local name=$1; shift; printf "%-22s %s\n" "$name" "$(curl -s -o /dev/null -w '%{http_code} %{size_download} %{http_version}' "$@")"; }
req small $U/small.txt
req big $U/big.txt
req big-gzip -H 'Accept-Encoding: gzip' $U/big.txt
code big-gzip-code -H 'Accept-Encoding: gzip' $U/big.txt
req rewrite $U/r/42/abc
code deny403 "$U/small.txt?deny=1"
code notfound $U/nope
req php $U/app/
req php-iconv $U/app/info.php
req php-gzip -H 'Accept-Encoding: gzip' --compressed $U/app/
req proxy $U/proxy/small.txt
req proxy-php $U/proxy/app/
req https -k $US/small.txt
req https-big -k $US/big.txt
req https-php -k $US/app/
code h2-tls -k --http2 $US/big.txt
code h2c --http2 $U/big.txt
code h2-prior --http2-prior-knowledge $U/small.txt
req range -r 100-200 $U/big.txt
code head -I $U/big.txt
code status $U/server-status?auto
req post-php -d "a=1&b=2" $U/app/
for i in $(seq 1 30); do curl -s -k $US/app/ -o /dev/null -w '%{http_code}\n'; done | sort | uniq -c | sed 's/^/https-php-x30 /'
