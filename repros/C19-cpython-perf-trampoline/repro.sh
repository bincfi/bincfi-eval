#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C19: CPython 3.12's perf profiling support (-X perf, PYTHONPERFSUPPORT=1,
# sys.activate_stack_trampoline("perf")) copies a small assembly trampoline into fresh
# executable memory for every Python code object, so `perf` can show Python frames.
# It is a production profiling feature (no JIT involved). Under binCFI deny mode the
# executable mapping is refused (EACCES).
source ~/bincfi-eval/repros/common.sh
unset LD_LIBRARY_PATH
cd $T
S='import sys
def f(n): return n if n < 2 else f(n-1) + f(n-2)
print("perf trampoline active:", sys.is_stack_trampoline_active(), "fib:", f(20))'
for how in "-X perf" "env PYTHONPERFSUPPORT=1"; do
  hdr "$how"
  if [ "$how" = "-X perf" ]; then o1=$(/usr/bin/python3.12 -X perf -c "$S" 2>&1); o2=$(bc_run /usr/bin/python3.12 -X perf -c "$S" 2>&1); rc=$?
  else o1=$(PYTHONPERFSUPPORT=1 /usr/bin/python3.12 -c "$S" 2>&1); o2=$(PYTHONPERFSUPPORT=1 bc_run /usr/bin/python3.12 -c "$S" 2>&1); rc=$?; fi
  echo "original : $o1"; echo "protected: [exit $rc] $(echo "$o2" | tail -4)"
done
hdr "sys.activate_stack_trampoline('perf') at run time"
P='import sys
try:
    sys.activate_stack_trampoline("perf"); print("activated:", sys.is_stack_trampoline_active())
except BaseException as e:
    print("raised", type(e).__name__, e, "| cause:", repr(e.__cause__ or e.__context__))'
echo "original : $(/usr/bin/python3.12 -c "$P" 2>&1)"
echo "protected: $(bc_run /usr/bin/python3.12 -c "$P" 2>&1 | tail -3)"
