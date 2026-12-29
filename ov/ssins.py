#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""ssins.py DATA MODULE-SUBSTRING BUCKET... -- samples per instruction inside one module's runtime routines
(e.g. call.sspush, ret.check, jmp.lookup), with the disassembly: where the stall cycles of a routine land.
Skid: a sample is charged to the instruction after the one that stalled."""
import bisect, collections, subprocess, sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).parent))
import classify as C

data, modsub, want = sys.argv[1], sys.argv[2], set(sys.argv[3:])
out = subprocess.run([C.PERF, "script", "-i", data, "-F", "pid,ip,dso,dsoff"], capture_output=True, text=True).stdout
hist = collections.Counter()
path = None
for line in out.splitlines():
    m = C.LINE.match(line)
    if not m or modsub not in m.group(3):
        continue
    path = m.group(3)
    hist[int(m.group(4), 16)] += 1
lst = C.listing(path)
code_start, code_size, starts, buckets = lst
# file offset -> vaddr: perf's dsoff is a file offset
ld = C.loads(path)


def vaddr(off):
    for po, pv, fs in ld:
        if po <= off < po + fs:
            return off - po + pv
    return None


ranges = collections.defaultdict(lambda: [1 << 62, 0])
per = collections.defaultdict(collections.Counter)
tot = sum(hist.values())
for off, n in hist.items():
    a = vaddr(off)
    if a is None:
        continue
    if not (code_start <= a < code_start + code_size):
        continue
    b = buckets[bisect.bisect_right(starts, a - code_start) - 1]
    if b in want:
        per[b][a] += n
for b in sorted(want):
    c = per[b]
    if not c:
        continue
    lo, hi = min(c), max(c)
    dis = subprocess.run(["objdump", "-d", "--no-show-raw-insn", f"--start-address={lo:#x}",
                          f"--stop-address={hi + 16:#x}", path], capture_output=True, text=True).stdout
    n = sum(c.values())
    print(f"## {b}: {n} samples = {100 * n / tot:.1f}% of {path.split('/')[-1]}'s samples")
    for l in dis.splitlines():
        l2 = l.strip()
        if not l2 or ":" not in l2:
            continue
        try:
            a = int(l2.split(":")[0], 16)
        except ValueError:
            continue
        print(f"{c.get(a, 0):7d} {100 * c.get(a, 0) / n:5.1f}%  {l2}")
