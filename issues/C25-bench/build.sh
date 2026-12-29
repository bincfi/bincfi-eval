#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# builds the C25 benchmark; protected copies with BCV=<variant> (default m14); then: (BCV=m14; source ~/bincfi-eval/lib/variant.sh; ./bench.sh)
set -e; cd "$(dirname "$0")"
gcc -O2 -fcf-protection -o plain b.c
gcc -O2 -fcf-protection=none -mindirect-branch=thunk -o rp-gcc b.c
gcc -O2 -fcf-protection=none -mindirect-branch=thunk -mfunction-return=thunk -o rp-gcc-ret b.c
clang -O2 -mretpoline -o rp-clang b.c
gcc -O2 -fcf-protection=none -mindirect-branch=thunk-extern -o thunk-jmp b.c thunk-jmp.s
BCV=${BCV:-m14}; source ~/bincfi-eval/lib/variant.sh
for p in plain thunk-jmp; do $B rewrite --loader "$LDR" --store "$BINCFI_STORE" $p -o $p.cfi --prewarm -q; done
