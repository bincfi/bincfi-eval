#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C18: false "CFI violation: ret (return address changed; shadow stack)" -> SIGABRT, in a legal
# program, when asynchronous signals run their handler on a sigaltstack (SA_ONSTACK) and the
# alternate stack ranks "above" the thread stack in binCFI's slot order (signed compare of the
# low 32 bits of addresses). Which way it ranks is decided by ASLR at each launch.
#   part 1: a 60-line C program with the ranking forced each way (deterministic)
#   part 2: CPython 3.12 with faulthandler enabled (pytest's default; -X faulthandler;
#           PYTHONFAULTHANDLER=1) running test_signal's StressTest loop; ranking reported per run
source ~/bincfi-eval/repros/common.sh
D=$(dirname $(readlink -f $0))/src
gcc -O2 -o $T/altstack_race $D/altstack_race.c
bc_rewrite $T/altstack_race -o $T/altstack_race.cfi > $T/rw.log 2>&1 || { tail $T/rw.log; exit 1; }
hdr "part 1: C program, SIGALRM every 10 us, handler on a sigaltstack, 6 s per run"
for pos in below above; do
  printf "original  %-5s: %s\n" $pos "$($T/altstack_race $pos 6 | tail -1)"
  for k in 1 2 3; do
    s=$(date +%s.%N); o=$(timeout 60 $T/altstack_race.cfi $pos 6 2>&1); rc=$?
    printf "protected %-5s: [exit %s after %.1fs] %s\n" $pos $rc "$(echo "$(date +%s.%N) - $s" | bc)" "$(echo "$o" | grep -E '^ok|violation' | tail -1)"
  done
done
hdr "part 2: CPython 3.12 + faulthandler, test_signal StressTest loop (10,000 rounds)"
unset LD_LIBRARY_PATH
printf "original: %s\n" "$(/usr/bin/python3.12 $D/cpython_stress.py 2>&1 | tail -1)"
for i in 1 2 3 4 5 6; do
  o=$(cd $T && timeout 120 "$B" run --loader "$LDR" --store "$BINCFI_STORE" /usr/bin/python3.12 $D/cpython_stress.py 2>&1); rc=$?
  echo "protected run $i: [exit $rc] altstack $(echo "$o" | grep -o 'ABOVE\|below') | $(echo "$o" | grep -E '^ok|violation' | cut -c1-100)"
done
hdr "part 3: CPython 3.12 + faulthandler, a 1 kHz SIGPROF sampling profiler (setitimer), CPU work for 20 s"
printf "original: %s\n" "$(/usr/bin/python3.12 $D/cpython_profiler.py 20 2>&1 | tail -1)"
for i in 1 2 3 4; do
  o=$(cd $T && timeout 120 "$B" run --loader "$LDR" --store "$BINCFI_STORE" /usr/bin/python3.12 $D/cpython_profiler.py 20 2>&1); rc=$?
  echo "protected run $i: [exit $rc] altstack $(echo "$o" | grep -o 'ABOVE\|below') | last progress: $(echo "$o" | grep '^samples' | tail -1) | $(echo "$o" | grep -E '^ok|violation' | cut -c1-90)"
done
