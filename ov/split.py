#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""split.py CAMPAIGN.txt [CAMPAIGN2.txt ...] --prof DIR [--md] -- where the extra user CPU of m5d goes, per benchmark.

Rounds are paired: every delta "m5d - X" is taken within one round (same load), then the median over rounds.
Several campaign files may be given; their rounds are pooled (a bench present in a later file replaces the
earlier file's rounds for that bench, so a focused re-run supersedes the noisy one).

Columns (user CPU per request in us, py: s per run; sys is shown apart):
  E        m5d - orig
  calls    (m5d - noss) * c/(c+r)    c, r = m5d profile shares of call.* and ret.* buckets
  returns  (m5d - noss) * r/(c+r)    the shadow-stack pair is causal (noss); only its split is by profile
  icall    m5d user * share(icall.*) in m5d   (profile: lower bound)
  jumps    (m5d - jfix) + best user * share(jmp.*) in best   (causal misprediction + profiled residual lookup)
  xmod     (m5d - xfast) + best user * share(plt.*, xmod) in best   (causal dispatcher + profiled residual)
  resid    E - the above: code growth (i-cache/iTLB/BTB), lookup-table cache misses, skid, interactions
  sys      m5d - orig sys time
"""
import collections, json, statistics, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from classify import GROUP  # bucket -> call/ret/icall/plt/xmod/jmp/app/other...

args = sys.argv[1:]
prof = Path(args[args.index("--prof") + 1]); del args[args.index("--prof"):args.index("--prof") + 2]
md = "--md" in args
camps = [a for a in args if not a.startswith("--")]

# data[(b, sub)][round_key][variant] = (user, sys) per request
data = collections.defaultdict(lambda: collections.defaultdict(dict))
order = []
for ci, camp in enumerate(camps):
    fresh = set()
    for line in open(camp):
        f = line.split()
        if line.startswith("#") or len(f) < 9 or f[0] == "p":
            continue
        r, v, b, sub, metric, val = f[:6]
        kv = dict(x.split("=") for x in f[6:] if "=" in x)
        try:
            val = float(val)
        except ValueError:
            continue
        key = (b, sub)
        if key not in fresh:          # first line of this bench in this file: drop older files' rounds
            if ci > 0 and key in data:
                data[key].clear()
            fresh.add(key)
        if key not in order:
            order.append(key)
        u, s, w = float(kv["user"]), float(kv["sys"]), float(kv["wall"])
        if metric != "seconds":
            n = val * w
            u, s = u / n * 1e6, s / n * 1e6
        data[key][(ci, r)][v] = (u, s)


def pdelta(key, a, b, idx=0):
    """median over rounds of a - b (paired), with min and max"""
    d = [rv[a][idx] - rv[b][idx] for rv in data[key].values() if a in rv and b in rv]
    return (statistics.median(d), min(d), max(d), len(d)) if d else None


def med(key, v, idx=0):
    x = [rv[v][idx] for rv in data[key].values() if v in rv]
    return statistics.median(x) if x else None


def shares(v):
    p = prof / f"prof-{v}.json"
    out = {}
    if not p.exists():
        return out
    for name, e in json.loads(p.read_text()).items():
        bk, n = e["buckets"], e["samples"] or 1
        g = collections.Counter()
        for k, c in bk.items():
            fam = GROUP.get(k, "other")
            g[fam if fam in ("call", "ret", "icall", "plt", "jmp", "xmod") else "app"] += c
        out[name] = {k: c / n for k, c in g.items()}
    return out


Pm, Pb = shares("m5d"), shares("best")
cols = ["E", "calls", "returns", "icall", "jumps", "xmod", "resid", "sys"]
res = {}
for key in order:
    name = "-".join(key)
    E = pdelta(key, "m5d", "orig")
    if not E or name not in Pm:
        continue
    pm, pb = Pm[name], Pb.get(name, {})
    mu, bu = med(key, "m5d"), med(key, "best")
    SS = pdelta(key, "m5d", "noss"); JM = pdelta(key, "m5d", "jfix"); XM = pdelta(key, "m5d", "xfast")
    c, r = pm.get("call", 0), pm.get("ret", 0)
    row = {"E": E[0]}
    row["calls"] = SS[0] * c / (c + r) if SS else None
    row["returns"] = SS[0] * r / (c + r) if SS else None
    row["icall"] = mu * pm.get("icall", 0)
    jres = bu * pb.get("jmp", 0) if bu is not None and pb else 0
    xres = bu * (pb.get("plt", 0) + pb.get("xmod", 0)) if bu is not None and pb else 0
    row["jumps"] = (JM[0] if JM else 0) + jres
    row["xmod"] = (XM[0] if XM else 0) + xres
    row["resid"] = E[0] - sum(row[k] or 0 for k in ("calls", "returns", "icall", "jumps", "xmod"))
    row["sys"] = pdelta(key, "m5d", "orig", 1)[0]
    row["_rng"] = {"E": E, "SS": SS, "JM": JM, "XM": XM, "jres": jres, "xres": xres,
                   "orig": med(key, "orig"), "m5d": mu, "fw": pdelta(key, "m5d", "fwdopt"),
                   "fwo": pdelta(key, "fwdopt", "orig")}
    res[name] = row


def fmt(x, py):
    return "-" if x is None else (f"{x:.3f}" if py else f"{x:.2f}" if abs(x) < 10 else f"{x:.0f}")


print("| bench | orig user | E = m5d-orig user | calls | returns | icall check | jumps | PLT+x-module | residual | kernel (sys) |")
print("|---|---|---|---|---|---|---|---|---|---|")
for name, row in res.items():
    py = name.startswith("py")
    E = row["E"]
    cells = [fmt(row["_rng"]["orig"], py), fmt(E, py)]
    for k in ("calls", "returns", "icall", "jumps", "xmod", "resid"):
        x = row[k]
        cells.append("-" if x is None else f"{fmt(x, py)} ({100 * x / E:.0f}%)")
    cells.append(fmt(row["sys"], py))
    print(f"| {name} | " + " | ".join(cells) + " |")

print()
print("Causal deltas, user, paired by round: median [min..max] (n rounds)")
print()
print("| bench | E | SS = m5d-noss | JMPm = m5d-jfix | XMODd = m5d-xfast | m5d-fwdopt | fwdopt-orig | jmp resid (best prof) | xmod resid (best prof) |")
print("|---|---|---|---|---|---|---|---|---|")
for name, row in res.items():
    py = name.startswith("py")
    g = row["_rng"]

    def rr(t):
        return "-" if not t else f"{fmt(t[0], py)} [{fmt(t[1], py)}..{fmt(t[2], py)}] ({t[3]})"
    print(f"| {name} | {rr(g['E'])} | {rr(g['SS'])} | {rr(g['JM'])} | {rr(g['XM'])} | {rr(g['fw'])} | {rr(g['fwo'])} "
          f"| {fmt(g['jres'], py)} | {fmt(g['xres'], py)} |")

json.dump({k: {kk: vv for kk, vv in v.items() if kk != "_rng"} for k, v in res.items()},
          open(prof / "split.json", "w"), indent=1)
