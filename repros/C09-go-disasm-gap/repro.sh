#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C09: Every Go binary that links crypto/* (i.e. net/http, TLS, every cloud Go service) fails at start-up
# with a false CFI violation. Root cause: crypto/internal/boring/sig.StandardCrypto (sig_amd64.s) is a
# marker of raw bytes: `jmp +0x1d` followed by data. The sweep sees "a branch into an instruction" and
# turns everything from there up to "the next known target or anchor" into a gap (data). Go code has no
# .eh_frame and a static Go binary exports no symbols, so there is no anchor: the gap runs to the end of
# .text and every function after the marker (package init functions, most of the program) has no
# translation. runtime.doInit1 calls the first init function in the gap -> violation.
source ~/bincfi-eval/repros/common.sh
D=$(dirname $(readlink -f $0)); G=$EV/go/bin/go
export GOPATH=$EV/gopath GOCACHE=$EV/gocache GOTOOLCHAIN=local CGO_ENABLED=0
mkdir -p $T/sp $T/sc; cp $D/src/hello.go $T/sp/main.go; cp $D/src/hellocrypto.go.txt $T/sc/main.go
for x in p c; do (cd $T/s$x && printf 'module m\ngo 1.22\n' > go.mod && $G build -o ../$x .); done
for x in p c; do bc_rewrite $T/$x -o $T/$x.cfi -q; done
hdr "plain Go program (fmt, strings, maps; no crypto)"; $T/p; $T/p.cfi; echo "protected rc=$?"
hdr "same program + crypto/sha256";                    $T/c; $T/c.cfi; echo "protected rc=$? (134 = SIGABRT after violation)"
hdr "where the violation lands (symbolized)"
V=$($T/c.cfi 2>&1 | grep -oE "icall at 0x[0-9a-f]+ to 0x[0-9a-f]+")
echo "$V"; echo "$V" | grep -oE "0x[0-9a-f]+" | $G tool addr2line $T/c | paste - - | sed 's/^/  /'
hdr "bincfi analyze: disassembly gaps"
$B analyze $T/c --json -o $T/an.json > /dev/null 2>&1
python3 -c "
import json,sys; a=json.load(open('$T/an.json')); d=a['disassembly']
print('  instructions decoded:', d['instructions'])
for g in d['gaps']: print('  gap', g['start'], '-', g['end'], ':', g['reason'])"
readelf -SW $T/c | grep ' .text ' | awk '{for(i=1;i<=NF;i++) if($i==".text") printf "  .text: 0x%s - 0x%x\n", $(i+2), strtonum("0x"$(i+2))+strtonum("0x"$(i+4))}'
echo "  gap start symbol: $(echo $(python3 -c "import json; print(json.load(open('$T/an.json'))['disassembly']['gaps'][0]['start'])") | $G tool addr2line $T/c | head -1)"
objdump -d $T/c --start-address=0x$(python3 -c "import json; print(json.load(open('$T/an.json'))['disassembly']['gaps'][0]['start'][2:])") 2>/dev/null | grep -m3 -E "^\s+[0-9a-f]+:" | sed 's/^/  /'
