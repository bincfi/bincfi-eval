#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""sessk.py SID... : JSON of kernel-side counters summed over every live process (all threads) of the
given sessions and of their descendants: minor/major faults (stat, with reaped children), voluntary/involuntary context
switches (per thread, from /proc/PID/task/*/status), read/write syscall counts (/proc/PID/io)."""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sessprocs import procs  # noqa: E402
sids = {int(s) for s in sys.argv[1:]}
t = dict(minflt=0, majflt=0, vcsw=0, ivcsw=0, syscr=0, syscw=0, nproc=0, nthr=0)
for p, f in procs(sids):
    try:
        # f[7]=minflt f[8]=cminflt f[9]=majflt f[10]=cmajflt
        t["minflt"] += int(f[7]) + int(f[8]); t["majflt"] += int(f[9]) + int(f[10]); t["nproc"] += 1
        for tid in os.listdir(f"/proc/{p}/task"):
            for line in open(f"/proc/{p}/task/{tid}/status"):
                if line.startswith("voluntary_ctxt_switches"):
                    t["vcsw"] += int(line.split()[1])
                elif line.startswith("nonvoluntary_ctxt_switches"):
                    t["ivcsw"] += int(line.split()[1])
            t["nthr"] += 1
        for line in open(f"/proc/{p}/io"):
            k, v = line.split(":")
            if k in ("syscr", "syscw"):
                t[k] += int(v)
    except (OSError, ValueError):
        continue
print(json.dumps(t))
