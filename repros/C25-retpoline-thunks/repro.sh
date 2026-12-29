#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C25: retpolines (clang -mretpoline, GCC -mindirect-branch=thunk) make every indirect call a call to a thunk that
# overwrites its own return address with the target (`call 1f; ...; 1: mov %r11,(%rsp); ret`). binCFI's shadow
# stack takes that `ret` for a changed return address (m14 and snap alike; on snap the 10-line clang case passes): false "CFI violation: ret (return address
# changed; shadow stack)", SIGABRT, at the first indirect call. OpenSSH's configure adds -mretpoline for clang by
# default (hardening flags), so the Bin-CFI paper's experiment, a clang-built ssh/scp, stops at start-up
# (bce cover <v> sshclang: login, scp, sftp, ssh-keygen all abort). rp.c: 10 lines, one function-pointer call.
source ~/bincfi-eval/repros/common.sh
D=$(dirname "$(readlink -f "$0")")
gcc -O2 -o $T/rp-plain "$D/rp.c" || exit 2
command -v clang > /dev/null && clang -O2 -mretpoline -o $T/rp-clang "$D/rp.c"
gcc -O2 -mindirect-branch=thunk -fcf-protection=none -o $T/rp-gcc "$D/rp.c"
hdr "the thunks"
for p in rp-clang rp-gcc; do [ -x $T/$p ] || continue; echo "$p:"
  objdump -d --no-show-raw-insn $T/$p | awk '/<__(llvm_retpoline|x86_indirect_thunk)_[a-z0-9]+>:/,/^$/' | sed 's/^ */  /' | head -8; done
hdr "original vs protected"
for p in rp-plain rp-clang rp-gcc; do [ -x $T/$p ] || { echo "$p: no compiler"; continue; }
  $B rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS $T/$p -o $T/$p.cfi --prewarm -q
  echo "$p: original $($T/$p 7) | protected: $($T/$p.cfi 7 2>&1) [exit $?]"; done
W=$EV/work/openssh-clang/inst/bin/ssh-keygen
if [ -x "$W" ]; then hdr "the clang-built OpenSSH 9.6p1 (lib/build-openssh-clang.sh): ssh-keygen -t ed25519"
  echo "calls through the thunk: $(objdump -d --no-show-raw-insn $W | grep -c 'call.*__llvm_retpoline')"
  $B prewarm --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS -q $W > /dev/null 2>&1
  $B run --loader "$LDR" --store "$BINCFI_STORE" $W -q -t ed25519 -N '' -f $T/k 2>&1 | head -2; fi
