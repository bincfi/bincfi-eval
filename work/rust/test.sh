#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Rust CLI battery: ripgrep 14.1 and fd 9.0 (Ubuntu builds), original vs protected (tip), deny.
# Exercises: parallel directory walking (threads), regex engines (Rust regex, SIMD memchr, Aho-Corasick),
# PCRE2 via -P (JIT), gzip search (-z spawns gzip), JSON output, mmap, multiline, encoding, ignore files.
BCV=${BCV:-tip}; source ~/bincfi-eval/repros/common.sh
W=~/bincfi-eval/work/rust; RG=$R/usr/bin/rg; FD=$R/usr/lib/cargo/bin/fd; TREE=$R/usr
cmp1() {  # name, args...: compare sorted stdout + exit code
  local n=$1; shift
  local o1 o2 r1 r2
  # nt: drop rg's own elapsed-time fields (JSON summary/end records), which differ on every run
  nt() { sed -E 's/"elapsed(_total)?":\{[^}]*\}//g'; }
  o1=$("$RG" "$@" 2>/dev/null | nt | sort | md5sum); r1=${PIPESTATUS[0]}
  o2=$("$RG_CFI" "$@" 2>$T/err | nt | sort | md5sum); r2=${PIPESTATUS[0]}
  if [ "$o1" = "$o2" ] && [ $r1 = $r2 ]; then echo "same  rg $n"; else echo "DIFF  rg $n (exit $r1 vs $r2) $(head -c 300 $T/err | tr '\n' ' ')"; fi
}
cmp1 literal        -n --no-heading "GNU General Public" $TREE/share
cmp1 regex-unicode  -n -i '\b\w+_(init|exit)\s*\(' $TREE/include
cmp1 many-literals  -c -e alpha -e beta -e gamma -e delta -e epsilon $TREE/share/doc
cmp1 files-only     -l -j8 'Copyright \(C\) 20[0-2][0-9]' $TREE
cmp1 json           --json -m3 'TODO|FIXME' $TREE/include
cmp1 multiline      -U -c 'struct\s+\w+\s*\{\s*\n\s*int' $TREE/include
cmp1 pcre2-lookbehind -P -c '(?<=static )inline' $TREE/include
cmp1 pcre2-backref  -P -c '(\b\w{4,}\b) \1' $TREE/share/doc
cmp1 gzip-search    -z -c 'Debian' $TREE/share/doc
cmp1 types-glob     -t c -t py --files $TREE
cmp1 binary-mmap    --mmap -a -c 'ELF' $TREE/lib/x86_64-linux-gnu
cmp1 replace        -r 'X$1' -o 'lib(\w+)\.so' $TREE/lib/x86_64-linux-gnu
o1=$("$FD" -t f -e h . $TREE/include | sort | md5sum); o2=$("$FD_CFI" -t f -e h . $TREE/include 2>$T/err | sort | md5sum)
[ "$o1" = "$o2" ] && echo "same  fd ext-filter" || echo "DIFF  fd ext-filter $(head -c 300 $T/err)"
o1=$("$FD" -H -I '\.so\.[0-9]+$' $TREE/lib -x echo {/} | sort | md5sum); o2=$("$FD_CFI" -H -I '\.so\.[0-9]+$' $TREE/lib -x echo {/} 2>$T/err | sort | md5sum)
[ "$o1" = "$o2" ] && echo "same  fd exec-batch (spawns echo per file)" || echo "DIFF  fd exec-batch $(head -c 300 $T/err)"
echo "--- timing (rg over $TREE, 'GNU General Public', 3 runs each, best):"
for v in orig cfi; do b=999; for i in 1 2 3; do s=$(date +%s.%N); if [ $v = orig ]; then "$RG" -c "GNU General Public" $TREE >/dev/null 2>&1; else "$RG_CFI" -c "GNU General Public" $TREE >/dev/null 2>&1; fi; e=$(echo "$(date +%s.%N) - $s" | bc); b=$(echo "if ($e < $b) $e else $b" | bc); done; echo "$v best ${b}s"; done
