#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C04: PHP's default pcre.jit=1. The first preg_* call asks PCRE2 to JIT-compile; binCFI denies the
# executable mapping; PHP prints a warning and permanently falls back to the PCRE2 interpreter.
# Functionally correct, but (a) every process logs two lines (binCFI's own + PHP's warning) and
# (b) regex matching runs interpreted.
source ~/bincfi-eval/repros/common.sh
S='var_dump(preg_match("/(\d+)-(\w+)/", "id 42-abc", $m), $m[2]);'
hdr original;  $R/usr/bin/php8.3 -n -r "$S"
hdr protected; $PHP_CFI -n -r "$S"
hdr "protected with -d pcre.jit=0 (workaround: no warning)"; $PHP_CFI -n -d pcre.jit=0 -r "$S"
hdr "cost of losing the JIT: 200k matches of a typical routing regex"
B2='$t=microtime(true); for($i=0;$i<200000;$i++){ preg_match("#^/api/v(\d+)/users/([0-9a-f]{8})/orders(?:/(\d+))?$#", "/api/v2/users/deadbeef/orders/77", $m);} printf("%.3f s\n", microtime(true)-$t);'
printf "original  pcre.jit=1: "; $R/usr/bin/php8.3 -n -r "$B2"
printf "original  pcre.jit=0: "; $R/usr/bin/php8.3 -n -d pcre.jit=0 -r "$B2"
printf "protected pcre.jit=0: "; $PHP_CFI -n -d pcre.jit=0 -r "$B2"
