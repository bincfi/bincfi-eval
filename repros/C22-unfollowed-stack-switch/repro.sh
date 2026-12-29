#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C22: a user-space stack switch outside glibc/libgcc -> false "CFI violation: ret (return address changed;
# shadow stack)", SIGABRT. Since M5d (2fe96d9) the shadow stack is strict like CET's, with no fallback; a switch
# it does not follow (boost.context's jump_fcontext behind PHP fibers, Go's runtime gogo/mcall/systemstack) is
# an admitted limitation (usage.md section 9): `bincfi rewrite` warns "N stack switches binCFI does not follow"
# and the first return after such a switch stops the process. Versions before M5d (snap, tip) run both programs.
source ~/bincfi-eval/repros/common.sh
D=$(dirname $(readlink -f $0)); G=$EV/go/bin/go
export GOPATH=$EV/gopath GOCACHE=$EV/gocache GOTOOLCHAIN=local CGO_ENABLED=0

hdr "PHP 8.3 fiber (Ubuntu php8.3; Zend/asm jump_fcontext loads %rsp: mov %rdi,%rsp)"
cat > $T/f.php <<'EOF'
<?php
$f = new Fiber(function () { $x = Fiber::suspend('suspended'); echo "resumed with $x\n"; });
echo $f->start(), "\n"; $f->resume('ok'); echo "fiber done\n";
EOF
out=$($ORIG_PHP -n $T/f.php 2>&1); echo "original : $(echo $out)"
out=$($PHP_CFI -n $T/f.php 2>&1); rc=$?; echo "protected: $(echo $out) [exit $rc]"
w=$($B rewrite --loader "$LDR" --store $T/store $REWRITE_FLAGS "$ORIG_PHP" -o $T/php.cfi 2>&1 | grep -i 'stack switch')
echo "rewrite of php8.3: ${w:-(no stack-switch warning from this version)}"

hdr "plain Go program (fmt, strings, maps; same source as C09's, no crypto)"
mkdir -p $T/sp; cp $D/../C09-go-disasm-gap/src/hello.go $T/sp/main.go
(cd $T/sp && printf 'module m\ngo 1.22\n' > go.mod && $G build -o ../p .)
w=$(bc_rewrite $T/p -o $T/p.cfi 2>&1 | grep -i 'stack switch'); echo "rewrite: ${w:-(no stack-switch warning from this version)}"
echo "original : $($T/p 2>&1)"
out=$($T/p.cfi 2>&1); rc=$?; echo "protected: $(echo $out | cut -c1-200) [exit $rc]"
V=$(echo "$out" | grep -oE "at 0x[0-9a-f]+ to 0x[0-9a-f]+")
[ -n "$V" ] && echo "$V" | grep -oE "0x[0-9a-f]+" | $G tool addr2line $T/p | paste - - | sed 's/^/  violation: /'
