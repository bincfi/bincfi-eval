#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C17: binCFI's per-thread shadow-stack ring is sized from RLIMIT_STACK (16 KiB .. 4 GiB, MAP_NORESERVE).
# With `ulimit -s unlimited` every thread reserves the maximum. Under an address-space limit
# (RLIMIT_AS: `ulimit -v`, systemd LimitAS=, some batch/HPC/container setups) or with
# vm.overcommit_memory=2 (strict accounting ignores MAP_NORESERVE), thread creation then fails
# (or the protection is dropped) where the original program is fine.
source ~/bincfi-eval/repros/common.sh
P='import threading, resource
n = 0
def f(): pass
try:
    for i in range(64):
        t = threading.Thread(target=f); t.start(); t.join(); n += 1
    ts = [threading.Thread(target=__import__("time").sleep, args=(0.5,)) for _ in range(16)]
    [t.start() for t in ts]; [t.join() for t in ts]
    print("threads ok: 64 sequential + 16 concurrent")
except Exception as e:
    print("thread creation failed after", n, ":", e)'
for lim in "8192 unlimited" "unlimited unlimited" "unlimited 8000000" "8192 8000000"; do
  set -- $lim
  hdr "ulimit -s $1, ulimit -v $2"
  printf "original : "; ( ulimit -s $1; ulimit -v $2; /usr/bin/python3.12 -c "$P" 2>&1 | tail -1 )
  printf "protected: "; ( ulimit -s $1; ulimit -v $2; bc_run /usr/bin/python3.12 -c "$P" 2>&1 | tail -2 | tr '\n' ' '; echo )
done
