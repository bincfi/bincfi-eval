#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""cntsumm.py LOG DIR -- binCFI events per request from a MODE=cnt run (bench.sh output in LOG; counter snapshots
DIR/<bench>-<sub>.c0.json / .c1.json from ov/cnt.py). Per request = (c1 - c0) summed over processes and modules,
divided by (rate x window). A process that exists only at c1 counts from 0 (it started inside the window)."""
import json, sys
from pathlib import Path

SLOTS = {"call": 0, "ret": 1, "icall": 2, "plt": 3, "tail": 4, "jtab": 5, "ij": 6, "retjmp": 7,
         "x.icall": 18, "x.plt": 19, "x.tail": 20, "x.jtab": 21, "x.ij": 22, "x.retjmp": 23, "probe+": 14, "syshook": 13}
log, d = sys.argv[1], Path(sys.argv[2])
print("| bench | " + " | ".join(SLOTS) + " | top modules (calls) |")
print("|" + "---|" * (len(SLOTS) + 2))
for line in open(log):
    f = line.split()
    if len(f) < 4 or not f[-1].startswith("cntwin="):
        continue
    bench = f[0]  # "<bench> <sub> ..." when the log has the bench name first
    b, sub, metric, val = (f[0], f[1], f[2], float(f[3])) if f[2] in ("rps", "tps", "seconds") else (None, f[0], f[1], float(f[2]))
    win = float(f[-1].split("=")[1])
    reqs = 1.0 if metric == "seconds" else val * win
    tag = f"{b}-{sub}" if b else sub
    c0 = json.loads((d / f"{tag}.c0.json").read_text()); c1 = json.loads((d / f"{tag}.c1.json").read_text())
    tot = [0] * 32; per_mod = {}
    for pid, mods in c1.items():
        for m, v in mods.items():
            v0 = c0.get(pid, {}).get(m, [0] * 32)
            dv = [a - b for a, b in zip(v, v0)]
            tot = [a + b for a, b in zip(tot, dv)]
            per_mod[m] = per_mod.get(m, 0) + dv[0]
    cells = [f"{tot[i] / reqs:,.0f}" if tot[i] / reqs >= 10 else f"{tot[i] / reqs:.2f}" for i in SLOTS.values()]
    top = sorted(per_mod.items(), key=lambda kv: -kv[1])[:4]
    print(f"| {tag} | " + " | ".join(cells) + " | " + ", ".join(f"{m.split('.')[0][:14]} {100 * c / max(1, tot[0]):.0f}%" for m, c in top) + " |")
