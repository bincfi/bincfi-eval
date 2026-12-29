#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C24: GCC's interprocedural register allocation (-fipa-ra, on at -O2) keeps a switch's table base in a
# caller-saved register (%r9) across a call to a same-module function that never writes it. binCFI's jump-table
# walk treats every call as clobbering all caller-saved registers, loses the base, and leaves the dispatch an
# `ijmp` allowed only CALL and RET targets: every case is a false CFI violation. jt.c (30 lines): a loop over
# records with `if (check(c) < 0) return -1;` between the base's `lea` and `switch (c->type)`. The same source
# built with -fno-ipa-ra keeps the base in callee-saved %r13 and is recognized (shown below). (An earlier version
# of this header blamed the memory-operand bound and the loop: wrong; the walk gets the bound, 10, and loses only
# the base.) Found by bce cover gedit: libXi 1.8.1's 0x6504 has the shape (`lea table,%r9` at 0x64b8, `call
# 0x38a0` at 0x64eb, which never touches %r9) and runs at every GTK 3 start-up on X11 (gedit aborts first).
source ~/bincfi-eval/repros/common.sh
D=$(dirname "$(readlink -f "$0")")
gcc -O2 -fcf-protection -o $T/jt "$D/jt.c" || exit 2
$B rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS $T/jt -o $T/jt.cfi --prewarm -q
hdr "the dispatch (GCC 13 -O2)"
objdump -d --no-show-raw-insn $T/jt | awk '/<walk>:/,/^$/' | grep -E -B5 'notrack jmp' | sed 's/^ *//'
hdr "how binCFI checks it"
$B sites $T/jt.cfi | grep notrack
hdr "original vs protected, one record type per run"
for t in 0 1 2 3 8; do o=$($T/jt $t 2>&1); p=$($T/jt.cfi $t 2>&1); r=$?; echo "type $t: original $o | protected: $p [exit $r]"; done
hdr "the documented remedy for a false violation at a jump (usage.md 7: relax the site) does not help"
s=$(objdump -d --no-show-raw-insn $T/jt | awk '/<walk>:/,/^$/' | awk '/notrack jmp/{sub(":","",$1); print "0x" $1}')
$B rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS $T/jt -o $T/jt.relaxed --relax $s --prewarm -q
$B sites $T/jt.relaxed | grep notrack
echo "type 1, relaxed: $($T/jt.relaxed 1 2>&1) [exit $?]"
hdr "control: the same source with -fno-ipa-ra (base in callee-saved %r13) is recognized"
gcc -O2 -fcf-protection -fno-ipa-ra -o $T/jt-noipara "$D/jt.c" || exit 2
$B rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS $T/jt-noipara -o $T/jt-noipara.cfi --prewarm -q
$B sites $T/jt-noipara.cfi | grep notrack
echo "type 1, -fno-ipa-ra: original $($T/jt-noipara 1 2>&1) | protected $($T/jt-noipara.cfi 1 2>&1) [exit $?]"
hdr "libXi 1.8.1 (Ubuntu 24.04): the same shape at 0x6504"
X=/usr/lib/x86_64-linux-gnu/libXi.so.6.1.0
if [ -f $X ]; then $B rewrite --loader "$LDR" --store $T/s $REWRITE_FLAGS $X -o $T/libXi.cfi -q && $B sites --site 0x6504 $T/libXi.cfi | tail -1
else echo "(libXi not installed)"; fi
