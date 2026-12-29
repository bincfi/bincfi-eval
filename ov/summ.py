#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""summ.py CAMPAIGN.txt [--base orig] [--prof DIR] -- tables from ov/campaign.sh output (+ classify.py JSONs)

Table 1: throughput (median over rounds) and server CPU per request (user, sys; microseconds) per variant.
Table 2 (with --prof): where a variant's extra user CPU per request goes, from its profiled round:
   bucket share of the variant's user samples x its user us/req, minus the original's user us/req for app.
"""
import collections, json, statistics, sys
from pathlib import Path

args = sys.argv[1:]
camp = args[0]
base = "orig"
prof = None
if "--base" in args: base = args[args.index("--base") + 1]
if "--prof" in args: prof = Path(args[args.index("--prof") + 1])

rows = collections.defaultdict(list)   # (variant, bench, sub) -> [(tput, user, sys, wall, metric)]
order, variants = [], []
for line in open(camp):
    if line.startswith("#"): continue
    f = line.split()
    if len(f) < 9: continue
    rnd, v, b, sub, metric, val = f[:6]
    kv = dict(x.split("=") for x in f[6:] if "=" in x)
    try: val = float(val)
    except ValueError: continue
    if rnd == "p": continue
    key = (b, sub)
    if key not in order: order.append(key)
    if v not in variants: variants.append(v)
    rows[(v, b, sub)].append((val, float(kv["user"]), float(kv["sys"]), float(kv["wall"]), metric))

def med(v, b, sub):
    r = rows.get((v, b, sub))
    if not r: return None
    metric = r[0][4]
    tput = statistics.median(x[0] for x in r)
    if metric == "seconds":   # one run: CPU of the process; per "request" = per run
        u = statistics.median(x[1] for x in r); s = statistics.median(x[2] for x in r)
        return metric, tput, u * 1e6, s * 1e6, len(r)
    us = statistics.median(x[1] / (x[0] * x[3]) * 1e6 for x in r)
    ss = statistics.median(x[2] / (x[0] * x[3]) * 1e6 for x in r)
    return metric, tput, us, ss, len(r)

print(f"## Throughput and server CPU per request (median of rounds; CPU in us per request, py: s per run)\n")
hdr = "| bench | " + " | ".join(f"{v}" for v in variants) + " | " + " | ".join(f"{v}/{base}" for v in variants if v != base) + " | " + " | ".join(f"{v} user/sys" for v in variants) + " |"
print(hdr); print("|" + "---|" * (hdr.count("|") - 1))
for b, sub in order:
    m = {v: med(v, b, sub) for v in variants}
    if not m.get(base): continue
    metric = m[base][0]
    tp = [f"{m[v][1]:.0f}" if m[v] and metric != "seconds" else (f"{m[v][1]:.3f}s" if m[v] else "-") for v in variants]
    rat = []
    for v in variants:
        if v == base: continue
        if not m[v]: rat.append("-"); continue
        r = m[v][1] / m[base][1]
        rat.append(f"{(1 / r if metric == 'seconds' else r):.2f}")
    cpu = [f"{m[v][2] / (1e6 if metric == 'seconds' else 1):.2f}/{m[v][3] / (1e6 if metric == 'seconds' else 1):.2f}" if m[v] else "-" for v in variants]
    print(f"| {b}-{sub} | " + " | ".join(tp) + " | " + " | ".join(rat) + " | " + " | ".join(cpu) + " |")
print("\n(ratios are throughput ratios; for py the inverse time ratio, i.e. < 1 = slower)")

if prof:
    GROUPS = [("app", ["app"]), ("call", ["call.site", "call.stub", "call.sspush"]), ("ret", ["ret.site", "ret.check"]),
              ("icall", ["icall.stub", "icall.lookup"]), ("plt", ["plt.site", "plt.lookup"]), ("xmod", ["xmod"]),
              ("jmp", ["jmp.site", "jmp.lookup", "retjmp"]),
              ("other", ["sys", "sshook", "vdso", "signal", "rt.other", "other", "outside", "unknown", "data", "unlabelled"])]
    for v in variants:
        if v == base: continue
        pj = prof / f"prof-{v}.json"; po = prof / f"prof-{base}.json"
        if not pj.exists(): continue
        P = json.loads(pj.read_text()); PO = json.loads(po.read_text()) if po.exists() else {}
        print(f"\n## {v}: extra user CPU per request by mechanism (us/req; % of the variant's user CPU in brackets)\n")
        print("| bench | base user | " + " | ".join(g for g, _ in GROUPS) + " | extra user | extra sys |")
        print("|" + "---|" * (len(GROUPS) + 4))
        for b, sub in order:
            k = f"{b}-{sub}"
            if k not in P: continue
            mv, mb = med(v, b, sub), med(base, b, sub)
            if not mv or not mb: continue
            sc = 1e6 if mv[0] == "seconds" else 1
            uv, ub = mv[2] / sc, mb[2] / sc
            n = sum(P[k]["buckets"].values())
            cells = []
            for g, bs in GROUPS:
                share = sum(P[k]["buckets"].get(x, 0) for x in bs) / n
                val = share * uv - (ub if g == "app" else 0)
                cells.append(f"{val:+.2f} ({100 * share:.0f}%)")
            print(f"| {k} | {ub:.2f} | " + " | ".join(cells) + f" | {uv - ub:+.2f} | {(mv[3] - mb[3]) / sc:+.2f} |")
        print("\n(app = the variant's time in translated original code minus the original's whole user time: code"
              " that runs slower, plus sampling skid from instrumentation into the next original instruction)")

if "--kstat" in args:   # kernel-side events per request from runs/<v>/<bench>-<sub>.k0/k1.json (last round)
    kd = Path(args[args.index("--kstat") + 1])
    last = {}
    for line in open(camp):
        f = line.split()
        if len(f) < 9 or f[0] == "p" or line.startswith("#"): continue
        kv = dict(x.split("=") for x in f[6:] if "=" in x)
        try: last[(f[1], f[2], f[3])] = (float(f[5]), float(kv["wall"]), f[4])
        except ValueError: pass
    KEYS = ["vcsw", "ivcsw", "minflt", "syscr", "syscw"]
    print("\n## Kernel-side events per request (last round; vcsw/ivcsw = voluntary/involuntary context switches,"
          " sysc r/w = read/write-family syscalls)\n")
    print("| bench | " + " | ".join(f"{v} vcsw/ivcsw/minflt/syscr/syscw" for v in variants) + " |")
    print("|" + "---|" * (len(variants) + 1))
    for b, sub in order:
        cells = []
        for v in variants:
            p0, p1 = kd / v / f"{b}-{sub}.k0.json", kd / v / f"{b}-{sub}.k1.json"
            if (v, b, sub) not in last or not p0.exists() or not p1.exists(): cells.append("-"); continue
            val, wall, metric = last[(v, b, sub)]
            reqs = 1.0 if metric == "seconds" else val * wall
            a, c = json.loads(p0.read_text()), json.loads(p1.read_text())
            cells.append("/".join(f"{(c[x] - a[x]) / reqs:.2f}" for x in KEYS))
        print(f"| {b}-{sub} | " + " | ".join(cells) + " |")
