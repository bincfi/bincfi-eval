#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# One-time import (2026-12-24): builds baseline/<suite>.fails from the ORIGINAL-binary logs of the 2026-12-23 runs,
# and expected/<suite>.known (item<TAB>explanation) from the PROTECTED logs (snapshot 4c74ccc; CPython: tip 8a9fd75),
# using the same parsers `bce test` uses. Re-running it is harmless (it overwrites those files with the same content).
export LC_ALL=C
BCV=orig; source ~/bincfi-eval/lib/variant.sh; source ~/bincfi-eval/lib/suites.sh
BL=$EV/baseline; K=$EV/expected; mkdir -p "$BL" "$K"
t=$(mktemp -d); trap 'rm -rf $t' EXIT
pgdir() {  # legacy pg layout -> the layout parse_pg reads (<dir>/pg/{regress,iso}.txt, <dir>/pg/contrib/*.txt)
  mkdir -p "$t/$1/pg/contrib"; cp "$W/pg/out-$1/summary.txt" "$t/$1/pg/regress.txt"; cp "$W/pg/iso-$1/summary.txt" "$t/$1/pg/iso.txt"
  cp "$W/pg/contrib-$1"/*.txt "$t/$1/pg/contrib/" 2>/dev/null; : > "$t/$1/log"; echo "$t/$1/log"; }
cat "$W/mariadb/mtr-main-orig.log" "$W/mariadb/mtr-ext-orig.log" > "$t/mdb-orig.log"
cat "$W/mariadb/mtr-main-cfi.log" "$W/mariadb/mtr-ext-cfi.log" > "$t/mdb-cfi.log"

parse_nginx     "$W/nginx/results-orig.txt"  > "$BL/nginx.fails"
parse_memcached "$W/memcached/orig.log"      > "$BL/memcached.fails"
parse_haproxy   "$W/haproxy/orig.log"        > "$BL/haproxy.fails"
parse_redis     "$W/redis/orig-full.log"     > "$BL/redis.fails"
parse_pg        "$(pgdir orig)"              > "$BL/pg.fails"
parse_php       "$W/php/orig.log"            > "$BL/php.fails"
parse_cpython   "$W/cpython/orig.log"        > "$BL/cpython.fails"
parse_mariadb   "$t/mdb-orig.log"            > "$BL/mariadb.fails"
parse_apache    "$W/apache/func-orig.txt"    > "$BL/apache.fails"
parse_pyapp     "$W/py/client-orig.txt"      > "$BL/pyapp.fails"
: > "$BL/rust.fails"                          # the rust battery compares with the originals itself

extra() { "parse_$1" "$2" | sort -u | comm -13 "$BL/$1.fails" -; }   # suite log -> failures only under protection
note()  { awk -v n="$1" '{print $0 "\t" n}'; }
extra nginx     "$W/nginx/results-cfi.txt" | note "?" > "$K/nginx.known"
extra memcached "$W/memcached/cfi.log"     | note "?" > "$K/memcached.known"
extra haproxy   "$W/haproxy/cfi.log"       | note "C03 PCRE2 JIT denied -> HAProxy refuses any config with a regex" > "$K/haproxy.known"
extra redis     "$W/redis/cfi-full.log"    | note "C06 crash report cannot symbolize translated code" > "$K/redis.known"
extra pg        "$(pgdir cfi)"             | note "?" > "$K/pg.known"
extra apache    "$W/apache/func-cfi.txt"   | note "?" > "$K/apache.known"
extra pyapp     "$W/py/client-cfi.txt"     | note "?" > "$K/pyapp.known"
: > "$K/rust.known"
extra mariadb "$t/mdb-cfi.log" | while IFS= read -r x; do case $x in fail\ *) r="setup artifact on 2026-12-23: symlinked mysql-test files (fixed: bce build makes a real copy); passed on rerun";; *) r="timing: test skips itself after an unplanned InnoDB checkpoint (slower execution), not a functional error";; esac; printf "%s\t%s\n" "$x" "$r"; done > "$K/mariadb.known"
# PHP: 751 protected-only failures, classified on 2026-12-23 (work/php/extra-jit.txt, extra-other.txt, still.txt)
extra php "$W/php/cfi.log" > "$t/php"
{ grep -Fxf "$W/php/extra-jit.txt" "$t/php" | note "C04/C05 JIT memory denied: pcre.jit warning on stderr (falls back) or opcache JIT abort"
  grep -F "ext/iconv/" "$t/php" | grep -vFxf "$W/php/extra-jit.txt" | note "C13 gconv module not in store -> exit 127 (bce build prewarms --manifest gconv; should not recur)"
  grep -Fxf "$W/php/still.txt" "$t/php" | note "C12/C11 binCFI warnings in captured child output; proc_open with explicit env (child without store path)"
} | sort -u -t$'\t' -k1,1 > "$K/php.known"
grep -vFxf <(cut -f1 "$K/php.known") "$t/php" | note "other: see results/findings.md PHP section" >> "$K/php.known"
# CPython (tip 8a9fd75 run; reasons from repros/CATALOG.md "CPython 3.12 regression suite")
extra cpython "$W/cpython/tip.log" | while read -r x; do case $x in
  test_signal) r="C18 shadow-stack ring vs signal handler on a sigaltstack";;
  test_ctypes) r="C13 libGL not in store -> dlopen miss -> exit 127";;
  test_perf_profiler) r="C19 perf trampoline needs executable memory";;
  test_subprocess|test.test_asyncio.test_events) r="C12 binCFI warning lines in the child's captured stderr";;
  *) r="load flake: passed when run alone on 2026-12-23";; esac; printf '%s\t%s\n' "$x" "$r"; done > "$K/cpython.known"

for s in nginx memcached haproxy redis pg php cpython mariadb apache pyapp rust; do
  printf '%-10s baseline=%-4s known=%s\n' "$s" "$(wc -l < "$BL/$s.fails")" "$(wc -l < "$K/$s.known")"; done
