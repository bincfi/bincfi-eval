#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""sesscpu.py SID... : print 'user sys' CPU seconds of every process in the given sessions and of their
descendants (PostgreSQL children call setsid(): its backends and background workers have sessions of their own)
(utime+cutime, stime+cstime: a reaped child's time is in its parent's c*time, a live one's in its own).
Also prints the pids it saw, on stderr, so a caller can attach perf to them."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sessprocs import procs  # noqa: E402
tck = os.sysconf("SC_CLK_TCK")
u = s = 0
pids = []
for p, f in procs({int(x) for x in sys.argv[1:]}):
    # f[0]=state f[1]=ppid f[3]=session ... utime=f[11] stime=f[12] cutime=f[13] cstime=f[14]
    u += int(f[11]) + int(f[13]); s += int(f[12]) + int(f[14]); pids.append(p)
print(f"{u / tck:.2f} {s / tck:.2f}")
print(",".join(pids), file=sys.stderr)
