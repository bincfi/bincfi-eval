#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C21: `bincfi rewrite NAME --prewarm` / `bincfi prewarm NAME` with a program named without a directory part
# (`server`, and also `./server`: pathlib turns it into `server`) silently prewarms none of its dependencies
# beyond the base set. deploy.dependencies() runs `ld.so NAME` in trace mode; ld.so looks a slash-less NAME up
# on the library search path, fails (exit 127, message on stderr), and dependencies() reads only stdout -> [].
# The copy then exits 127 in deny mode at the first dependency not already in the store. The documented demo
# (usage.md: `bincfi rewrite demo -o demo.cfi --prewarm -q`) only works because demo needs nothing but libc.
source ~/bincfi-eval/repros/common.sh
S=$T/store; mkdir -p "$S"; X=$R/usr/bin/redis-cli
hdr "what redis-cli needs (ldd)";  ldd "$X" | awk '{print "  " $1}'
hdr "fresh store; cd to the program's directory; rewrite it by bare name with --prewarm"
( cd "$(dirname "$X")" && "$B" rewrite --loader "$LDR" --store "$S" redis-cli -o "$T/bare.cfi" --prewarm -q ); echo "rewrite exit status $?"
BINCFI_STORE=$S "$T/bare.cfi" --version 2>&1 | head -2; echo "exit status ${PIPESTATUS[0]}"
hdr "same with ./redis-cli"
rm -rf "$S"; mkdir -p "$S"
( cd "$(dirname "$X")" && "$B" rewrite --loader "$LDR" --store "$S" ./redis-cli -o "$T/dot.cfi" --prewarm -q ); BINCFI_STORE=$S "$T/dot.cfi" --version 2>&1 | head -2; echo "exit status ${PIPESTATUS[0]}"
hdr "same program by absolute path (works)"
rm -rf "$S"; mkdir -p "$S"
"$B" rewrite --loader "$LDR" --store "$S" "$X" -o "$T/abs.cfi" --prewarm -q; BINCFI_STORE=$S "$T/abs.cfi" --version 2>&1 | head -2; echo "exit status ${PIPESTATUS[0]}"
hdr "the mechanism: ld.so given a bare name"
( cd "$(dirname "$X")" && LD_TRACE_LOADED_OBJECTS=1 /lib64/ld-linux-x86-64.so.2 redis-cli 2>&1 | head -1; echo "ld.so exit status ${PIPESTATUS[0]}" )
