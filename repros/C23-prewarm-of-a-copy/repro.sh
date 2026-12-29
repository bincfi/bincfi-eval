#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C23: `bincfi prewarm` accepts a binCFI copy as a program and rewrites it again. A copy keeps the original's
# build-id, so the result is filed under the ORIGINAL program's store key: `bincfi run <original>` and every
# exec of the original under the loader then get a rewrite of a rewrite (larger; it ran in the checks made here).
# On m5d, 3 of PostgreSQL's 36 copies are refused instead ("unsupported return (retf)" / "(iretd)": bytes of
# the copy's own layout decoded as code), a misleading error. Nothing warns that the input is already a copy.
source ~/bincfi-eval/repros/common.sh
P=$ORIG_PG_BIN; S=$T/store
for x in psql pg_test_timing; do $B rewrite --loader "$LDR" --store $S $REWRITE_FLAGS $P/$x -o $T/$x.cfi -q; done
hdr "build-ids: a copy keeps the original's"
for f in $P/psql $T/psql.cfi; do printf '  %-40s %s\n' "${f/#$EV\//}" "$(readelf -n $f | awk '/Build ID/{print $3}')"; done
hdr "prewarm given the copies (as a script looping over an install tree of copies would)"
$B prewarm --loader "$LDR" --store $S $REWRITE_FLAGS $T/psql.cfi $T/pg_test_timing.cfi 2>&1 | sed 's#'"$T"'#$T#g' | grep -E '[$]T/|failed|modules:' | head -8
hdr "what the store now holds under psql's build-id"
id=$(readelf -n $P/psql | awk '/Build ID/{print $3}'); e=$(find $S -type f -name "${id:2}*" | head -1)
o=$(stat -c %s $P/psql); c=$(stat -c %s $T/psql.cfi); s=$([ -n "$e" ] && stat -c %s "$e" || echo 0)
echo "  original $o bytes, copy $c bytes, store entry $s bytes"
[ "$s" -gt "$c" ] && echo "DOUBLE: the original's store entry is a rewrite of the copy"
echo "  run the original from the store: $($B run --loader "$LDR" --store $S $P/psql --version 2>&1 | head -1)"
