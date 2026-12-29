#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""model.py CAMPAIGN.txt [--cnt LOG...] [--micro DIR] [--prof DIR] -- the overhead of m5d per benchmark, split by
mechanism three ways:

 A. ablations (causal, in situ): from the campaign medians, user+sys CPU per request (py: seconds per run)
      SS    = m5d - noss     the shadow-stack call/return translation (direct + indirect call stubs, return check)
      JMPm  = m5d - jfix     the 'ret $128' return-misprediction of every tail/jtab/ij jump routine
      XMODd = m5d - xfast    the ld.so dispatcher on cross-module targets (PLT, icall, jumps)
      fwd   = m5d - fwdopt   all three at once (fwdopt = noss + jfix + xfast); interaction = SS+JMPm+XMODd-fwd
      rest  = fwdopt - orig  what remains: icall/jump lookups, the PLT probe, code growth, kernel
 B. count model: events per request (cnt variant) x per-event cost from the microbenchmarks (m5d - orig)
 C. profile: share of m5d user samples per bucket (classify.py JSON) -- lower bound, see skid
"""
import collections, json, statistics, sys
from pathlib import Path

args = sys.argv[1:]
camp = args[0]


def opt(name, n=1):
    if name not in args:
        return None
    i = args.index(name)
    return args[i + 1:i + 1 + n] if n > 1 else args[i + 1]


cnt_logs = []
if "--cnt" in args:
    i = args.index("--cnt") + 1
    while i < len(args) and not args[i].startswith("--"):
        cnt_logs.append(args[i]); i += 1
micro = Path(opt("--micro") or Path(__file__).parent / "micro")
mtag = opt("--mtag") or "r"   # micro result files <mtag>-<variant>.txt
prof = Path(opt("--prof")) if opt("--prof") else None

# ---- campaign medians
rows = collections.defaultdict(list)
order = []
for line in open(camp):
    f = line.split()
    if line.startswith("#") or len(f) < 9 or f[0] == "p":
        continue
    _, v, b, sub, metric, val = f[:6]
    kv = dict(x.split("=") for x in f[6:] if "=" in x)
    try:
        val = float(val)
    except ValueError:
        continue
    if (b, sub) not in order:
        order.append((b, sub))
    rows[(v, b, sub)].append((val, float(kv["user"]), float(kv["sys"]), float(kv["wall"]), metric))


def cpu(v, b, sub):
    """median (user, sys) per request in us; py: per run in s"""
    r = rows.get((v, b, sub))
    if not r:
        return None
    if r[0][4] == "seconds":
        return statistics.median(x[1] for x in r), statistics.median(x[2] for x in r)
    return (statistics.median(x[1] / (x[0] * x[3]) * 1e6 for x in r),
            statistics.median(x[2] / (x[0] * x[3]) * 1e6 for x in r))


def tot(v, b, sub):
    c = cpu(v, b, sub)
    return None if c is None else c[0] + c[1]


# ---- per-event costs from the microbenchmarks (ns): marginal m5d - orig
def mread(v):
    p = micro / f"{mtag}-{v}.txt"
    if not p.exists():
        return {}
    return {l.split()[0]: float(l.split()[1]) for l in p.read_text().splitlines() if len(l.split()) >= 2}


mo, mm = mread("orig"), mread("m5d")
cost = {}
if mo and mm:
    d = {k: mm[k] - mo[k] for k in mo if k in mm}
    pair = d["call-direct"]
    cost = {"pair": pair,                                   # one call + its return
            # the lookup of an indirect call, on top of the pair: noss keeps it and drops the pair
            "icall": (mread("noss").get("call-indirect", mo["call-indirect"]) - mo["call-indirect"]),
            "xplt": d["call-plt"] - pair,                   # a PLT call to another module, on top of the pair
            "xicall": d["call-xmod-ptr"] - pair,            # an indirect call to another module, on top of the pair
            "jtab": d["switch-seq"], "tail": d["tailcall-ptr"], "ij": d["goto-seq"]}

# ---- counts per request
SLOTS = {"call": 0, "ret": 1, "icall": 2, "plt": 3, "tail": 4, "jtab": 5, "ij": 6, "retjmp": 7,
         "x.icall": 18, "x.plt": 19, "x.tail": 20, "x.jtab": 21, "x.ij": 22, "x.retjmp": 23}
counts = {}
for log in cnt_logs:
    d = Path(log).parent / "cnt"
    for line in open(log):
        f = line.split()
        if len(f) < 5 or not f[-1].startswith("cntwin="):
            continue
        b, sub, metric, val = f[0], f[1], f[2], float(f[3])
        win = float(f[-1].split("=")[1])
        reqs = 1.0 if metric == "seconds" else val * win
        try:
            c0 = json.loads((d / f"{b}-{sub}.c0.json").read_text()); c1 = json.loads((d / f"{b}-{sub}.c1.json").read_text())
        except (OSError, ValueError):
            continue
        t = [0] * 32
        for pid, mods in c1.items():
            for m, v in mods.items():
                v0 = c0.get(pid, {}).get(m, [0] * 32)
                t = [a + (x - y) for a, x, y in zip(t, v, v0)]
        counts[(b, sub)] = {k: t[i] / reqs for k, i in SLOTS.items()}

# ---- profile shares
PG = {"call": ["call.site", "call.stub", "call.sspush"], "ret": ["ret.site", "ret.check"],
      "icall": ["icall.stub", "icall.lookup"], "plt": ["plt.site", "plt.lookup"], "xmod": ["xmod"],
      "jmp": ["jmp.site", "jmp.lookup", "retjmp"]}
P = json.loads((prof / "prof-m5d.json").read_text()) if prof and (prof / "prof-m5d.json").exists() else {}

unit = lambda b: "s" if b == "py" else "us"
print("## A. Ablations: extra CPU per request of m5d over the original, and how much each fix removes\n")
print("(user+sys, median of rounds; us per request, py: s per run. SS = shadow-stack call/return (m5d-noss), "
      "JMPm = ret-$128 jump misprediction (m5d-jfix), XMODd = ld.so dispatcher (m5d-xfast), rest = fwdopt-orig)\n")
print("| bench | orig | m5d | extra | SS | JMPm | XMODd | inter. | rest | inl saves | best=jfix+inl+xfast | sys extra |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
for b, sub in order:
    o, m = tot("orig", b, sub), tot("m5d", b, sub)
    if o is None or m is None:
        continue
    g = lambda v: (m - tot(v, b, sub)) if tot(v, b, sub) is not None else None
    ss, jm, xd, fw, il = g("noss"), g("jfix"), g("xfast"), g("fwdopt"), g("inl")
    rest = (tot("fwdopt", b, sub) - o) if tot("fwdopt", b, sub) is not None else None
    inter = (ss + jm + xd - fw) if None not in (ss, jm, xd, fw) else None
    bt = tot("best", b, sub)
    fmt = (lambda x: "-" if x is None else f"{x:+.3f}") if b == "py" else (lambda x: "-" if x is None else f"{x:+.1f}")
    pct = lambda x: "" if x is None or m == o else f" ({100 * x / (m - o):.0f}%)"
    so, sm = cpu("orig", b, sub)[1], cpu("m5d", b, sub)[1]
    print(f"| {b}-{sub} | {o:.3g} | {m:.3g} | {fmt(m - o)} | {fmt(ss)}{pct(ss)} | {fmt(jm)}{pct(jm)} | {fmt(xd)}{pct(xd)} | "
          f"{fmt(inter)} | {fmt(rest)}{pct(rest)} | {fmt(il)}{pct(il)} | "
          f"{'-' if bt is None else f'{bt:.3g} ({100 * (bt - o) / (m - o):.0f}% of extra left)'} | {fmt(sm - so)} |")

if counts and cost:
    print("\n## B. Count model: events per request x microbenchmark cost per event (m5d - orig)\n")
    print("per-event ns: " + ", ".join(f"{k} {v:.1f}" for k, v in cost.items()) + "\n")
    print("| bench | calls/req | icalls | x.plt | x.icall | jtab | tail | ij | calls+rets | icall | xmod | jumps | model total | measured user extra | model / measured |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for b, sub in order:
        c = counts.get((b, sub))
        cu_o, cu_m = cpu("orig", b, sub), cpu("m5d", b, sub)
        if not c or not cu_o or not cu_m:
            continue
        sc = 1e-9 if b == "py" else 1e-3   # ns -> s per run, or us per request
        e_pair = c["call"] * cost["pair"] * sc
        e_ic = c["icall"] * cost["icall"] * sc
        e_x = (c["x.plt"] * cost["xplt"] + c["x.icall"] * cost["xicall"]) * sc
        e_j = (c["jtab"] * cost["jtab"] + c["tail"] * cost["tail"] + c["ij"] * cost["ij"]) * sc
        modl = e_pair + e_ic + e_x + e_j
        meas = cu_m[0] - cu_o[0]
        f = (lambda x: f"{x:.3f}") if b == "py" else (lambda x: f"{x:.1f}")
        n = lambda x: f"{x / 1e6:.1f}M" if x >= 1e6 else (f"{x:,.0f}" if x >= 10 else f"{x:.2f}")
        print(f"| {b}-{sub} | {n(c['call'])} | {n(c['icall'])} | {n(c['x.plt'])} | {n(c['x.icall'])} | {n(c['jtab'])} | {n(c['tail'])} | {n(c['ij'])} | "
              f"{f(e_pair)} | {f(e_ic)} | {f(e_x)} | {f(e_j)} | {f(modl)} | {f(meas)} | {modl / meas:.2f} |")

if P:
    print("\n## C. Profile of m5d: share of user samples (lower bounds for instrumentation: skid moves stall cycles to the next original instruction)\n")
    print("| bench | " + " | ".join(PG) + " | app |")
    print("|" + "---|" * (len(PG) + 2))
    for b, sub in order:
        k = f"{b}-{sub}"
        if k not in P:
            continue
        bk = P[k]["buckets"]; n = sum(bk.values())
        print(f"| {k} | " + " | ".join(f"{100 * sum(bk.get(x, 0) for x in xs) / n:.0f}%" for xs in PG.values()) +
              f" | {100 * bk.get('app', 0) / n:.0f}% |")
