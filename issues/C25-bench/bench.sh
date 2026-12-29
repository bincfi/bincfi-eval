#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# best of 5, output must match the original's
N=200000000
for mode in 1 4; do
  extra=; [ $mode = 4 ] && extra=x
  want=$(./plain $N $extra)
  echo "== $mode target(s), $N calls"
  for p in plain plain.cfi thunk-jmp thunk-jmp.cfi rp-gcc rp-clang rp-gcc-ret; do
    best=
    for r in 1 2 3 4 5; do
      s=$(date +%s%N); out=$(./$p $N $extra 2>&1); rc=$?; e=$(date +%s%N)
      [ $rc = 0 ] && [ "$out" = "$want" ] || { best="FAIL rc=$rc $out"; break; }
      d=$(( (e - s) / 1000 )); [ -z "$best" ] || [ $d -lt $best ] && best=$d
    done
    case "$best" in FAIL*) echo "$p $best";; *) awk -v p=$p -v us=$best -v n=$N 'BEGIN{printf "%-14s %7.3f s  %6.2f ns/call\n", p, us/1e6, us*1000/n}';; esac
  done
done
