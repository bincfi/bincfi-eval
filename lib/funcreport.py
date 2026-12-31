#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# lib/funcreport.py -- the functionality report of one variant, from files bce already wrote (reads only).
#   python3 -I lib/funcreport.py VARIANT SUITE [--vs OTHER] [--timing FILE] [--repros "C24 C25 ..."] > FUNCTIONALITY.md
# SUITE: the bce test suite that ran the scenarios (cover, cover-light, cover-heavy, cover-paper).
# Sources: runs/<v>/<suite>.diff (NEW, FLAKY, KNOWN, KNOWN-BUT-PASSING, BASELINE-ONLY against baseline/ and
# expected/cover.known), runs/<v>/cover/{latest,summary,auto-prewarm}.tsv, runs/<v>/cover/triage.json (lib/triage.py),
# runs/<v>/cover/<app>/<scenario>/diff, runs/<v>/repro/status.txt, runs/<OTHER>/cover/latest.tsv (--vs).
import json, os, re, subprocess, sys, datetime, collections

EV = os.path.expanduser("~/bincfi-eval")
args = sys.argv[1:]
V, SUITE = args[0], args[1]
opt = {}
i = 2
while i < len(args):
    opt[args[i]] = args[i + 1]
    i += 2
RUNS = os.path.join(EV, "runs", V)
COVER = os.path.join(RUNS, "cover")
out = []
w = out.append


def read(p, default=""):
    try:
        return open(p, errors="replace").read()
    except OSError:
        return default


def tsv(p):
    return [l.rstrip("\n").split("\t") for l in read(p).splitlines() if l.strip() and not l.startswith("#")]


def sh(cmd):
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=30).stdout.strip()
    except Exception:
        return ""


def esc(s):
    return s.replace("|", "\\|")


# ---- the variant ----
conf = read(os.path.join(EV, "variants", V + ".conf"))
commit = (re.search(r"^COMMIT=(\S+)", conf, re.M) or [None, "?"])[1]
src = os.path.join(EV, "v", V, "src")
subject = sh("git -C %s log -1 --format='%%h %%s (%%cd)' --date=short 2>/dev/null" % src) or commit
GROUPS = ["light", "heavy", "paper", "cloud"]
groups = {}   # app -> its groups, in GROUPS order (an app may be in two, e.g. ssh in light and cloud)
for g in GROUPS:
    m = re.search(r'^CV_APPS_%s="([^"]*)"' % g.upper(), read(os.path.join(EV, "lib", "cover.sh")), re.M)
    for a in (m.group(1).split() if m else []):
        groups.setdefault(a, []).append(g)

# ---- results ----
latest = {r[1]: r for r in tsv(os.path.join(COVER, "latest.tsv")) if len(r) > 2}
sections = collections.OrderedDict()
cur = None
for line in read(os.path.join(RUNS, SUITE + ".diff")).splitlines():
    m = re.match(r"## ([A-Z-]+)", line)
    if m:
        cur = m.group(1)
        sections[cur] = []
    elif cur and line.strip():
        p = line.split("\t", 1)
        sections[cur].append((p[0], p[1] if len(p) > 1 else ""))
diff_head = read(os.path.join(RUNS, SUITE + ".diff")).splitlines()[:1]
triage = json.loads(read(os.path.join(COVER, "triage.json"), "{}") or "{}")
summ = {}
for r in tsv(os.path.join(COVER, "summary.tsv")):
    if len(r) < 3:
        continue
    app = r[2].split()[0]
    if len(r) > 3 and r[3] == "partial" and app in summ:
        continue
    summ[app] = r[2]
scope = [k for k in latest if not groups or SUITE == "cover" or SUITE.split("-")[-1] in groups.get(k.split("/")[0], [])]
# explanations as they are now (the .diff keeps the text of when the suite was compared)
kn = {r[0]: r[1] for r in tsv(os.path.join(EV, "expected", "cover.known")) if len(r) > 1}
for sec in ("KNOWN", "KNOWN-BUT-PASSING"):
    sections[sec] = [(k, kn.get(k, why)) for k, why in sections.get(sec, [])]
new = sections.get("NEW", [])
flaky = sections.get("FLAKY", [])
known = sections.get("KNOWN", [])
# a group's suite compares with the whole expected/cover.known: explanations of programs it did not run are not "passing"
scope_apps = {k.split("/")[0] for k in scope}
kbp = [(k, why) for k, why in sections.get("KNOWN-BUT-PASSING", []) if k.split("/")[0] in scope_apps]
bonly = sections.get("BASELINE-ONLY", [])
counts = collections.Counter(latest[k][2] for k in scope)

# ---- header ----
now = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
w("# binCFI functionality report: %s" % V)
w("")
w("| | |")
w("|---|---|")
w("| binCFI | `%s` |" % esc(subject))
w("| variant | `%s` (store `v/%s/store`, loader `~/bce-%s`) |" % (V, V, V))
w("| scenarios | `bce test %s %s`: %d scenarios of %d programs, original vs protected (whole process, deny mode; wait mode for apps with CV_WAIT) |"
  % (V, SUITE, len(scope), len({k.split('/')[0] for k in scope})))
w("| written | %s |" % now)
w("| machine | %s; %s; glibc %s |" % (sh("lscpu | sed -n 's/^Model name: *//p'") or "?", sh("uname -r"),
                                       sh("ldd --version | head -1 | awk '{print $NF}'")))
if diff_head:
    w("| compared with | %s |" % esc(diff_head[0].lstrip("# ")))
if opt.get("--timing") and os.path.exists(opt["--timing"]):
    t = [l for l in read(opt["--timing"]).splitlines() if l and not l.startswith("#")]
    w("| wall time | %s |" % esc("; ".join(re.sub(r"\s+", " ", l.split("  load")[0]) for l in t)))
w("")

# ---- verdict ----
w("## Verdict")
w("")
if not latest:
    w("**No scenario results.** `runs/%s/cover/latest.tsv` is missing: the run did not get to the scenarios. Read "
      "`runs/%s/%s.log`." % (V, V, SUITE))
elif new:
    w("**%d new failure%s** (failing under %s, passing on the original binaries, not explained in "
      "`expected/cover.known`): %s. Each is analysed below." % (len(new), "s" * (len(new) != 1), V,
                                                               ", ".join("`%s`" % k for k, _ in new)))
else:
    w("**No new failures.** Every scenario either passes, or fails for a reason already explained in "
      "`expected/cover.known`.")
w("")
w("- Scenario verdicts: " + ", ".join("%s %d" % (k, counts[k]) for k in
                                      ("PASS", "WARN", "JIT", "VIOLATION", "CRASH", "DIFF", "NONDET", "MISS", "TIMEOUT",
                                       "BROKEN", "SKIP") if counts[k]))
w("- New: %d; flaky (new, but passed when re-run alone): %d; known: %d; known but now passing (fixed?): %d; "
  "failing only on the original: %d" % (len(new), len(flaky), len(known), len(kbp), len(bonly)))
cases = collections.Counter()
for k, why in known:
    m = re.search(r"\b(C\d\d)\b", why)
    cases[m.group(1) if m else ("JIT" if why.startswith("JIT") else "other")] += 1
if cases:
    w("- Known failures by cause: " + ", ".join("%s %d" % c for c in cases.most_common()))
w("")


def scenario_block(k, why=""):
    r = latest.get(k)
    verdict, note = (r[2], r[7] if len(r) > 7 else "") if r else ("?", "")
    b = ["### `%s`: %s" % (k, verdict), ""]
    if why:
        b += ["Known explanation: %s" % why, ""]
    if note:
        b += ["Harness note: %s" % note, ""]
    t = triage.get(k)
    if t:
        b += [l for l in t["markdown"].splitlines()[2:]]
    d = read(os.path.join(COVER, k, "diff")).splitlines()
    if d and verdict not in ("VIOLATION", "CRASH"):
        b += ["Difference, original vs protected (first 40 lines of `runs/%s/cover/%s/diff`):" % (V, k), "", "```"]
        b += d[:40] + ["```", ""]
    bl = read(os.path.join(COVER, k, "binCFI-lines")).splitlines()
    if bl and not t:
        b += ["binCFI's messages:", "", "```"] + bl[:10] + ["```", ""]
    b += ["Files: `runs/%s/cover/%s/` (orig/, prot/, diff, binCFI-lines%s). Re-run: `./bce cover %s %s`."
          % (V, k, ", triage.md" if t else "", V, k), ""]
    return b


# ---- new failures ----
if new:
    w("## New failures")
    w("")
    w("These need a person: a binCFI regression, a gap no one has met before, or a scenario that is flaky in a new "
      "way. The likely cause comes from code shape and is a hint, not a diagnosis.")
    w("")
    for k, _ in new:
        out.extend(scenario_block(k))
if flaky:
    w("## Flaky")
    w("")
    w("New on this run but passed when re-run alone (timing in GUI scenarios, mostly): " +
      ", ".join("`%s`" % k for k, _ in flaky) + ". Logs: `runs/%s/cover-isolate.*.log`." % V)
    w("")

# ---- comparison ----
vs = opt.get("--vs")
if vs and os.path.exists(os.path.join(EV, "runs", vs, "cover", "latest.tsv")):
    other = {r[1]: r for r in tsv(os.path.join(EV, "runs", vs, "cover", "latest.tsv")) if len(r) > 2}
    ch = [(k, other[k][2], latest[k][2]) for k in sorted(scope) if k in other and other[k][2] != latest[k][2]]
    only = [k for k in scope if k not in other]
    oc = sh("sed -n 's/^COMMIT=//p' %s/variants/%s.conf" % (EV, vs))
    w("## Changes since %s (%s)" % (vs, oc))
    w("")
    if ch:
        better = [c for c in ch if c[2] in ("PASS", "SKIP")]
        worse = [c for c in ch if c[1] in ("PASS", "SKIP")]
        w("%d scenario%s changed verdict: %d now pass, %d stopped passing, %d changed between failure kinds." %
          (len(ch), "s" * (len(ch) != 1), len(better), len(worse), len(ch) - len(better) - len(worse)))
        w("")
        w("| scenario | %s | %s |" % (vs, V))
        w("|---|---|---|")
        for k, a, b in ch:
            w("| `%s` | %s | %s |" % (k, a, b))
    else:
        w("No scenario changed verdict.")
    if only:
        w("")
        w("%d scenario%s not run on %s%s" % (len(only), "s" * (len(only) != 1), vs,
          ": " + ", ".join("`%s`" % k for k in only) + "." if len(only) <= 12 else
          " (programs: %s)." % ", ".join(sorted({k.split("/")[0] for k in only}))))
    w("")

# ---- per program ----
w("## Per program")
w("")
w("Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's "
  "last full run, both sides and prewarming.")
w("")
w("| group | program | scenarios | verdicts | modules | time |")
w("|---|---|---|---|---|---|")
apps = collections.OrderedDict()
for k in sorted(scope, key=lambda k: (GROUPS.index((groups.get(k.split("/")[0]) or ["light"])[0]), k)):
    apps.setdefault(k.split("/")[0], []).append(k)
for a, ks in apps.items():
    c = collections.Counter(latest[k][2] for k in ks)
    s = summ.get(a, "")
    m = re.search(r"modules (\d+) \(dlopen (\d+)\)", s)
    t = re.search(r"\| (\d+m\d+s)\s*$", s)
    verd = ", ".join("%s %d" % (x, c[x]) for x in sorted(c, key=lambda x: (x != "PASS", x)))
    if any(x not in ("PASS", "SKIP") for x in c):
        verd = "**%s**" % verd
    w("| %s | %s | %d | %s | %s | %s |" % (", ".join(groups.get(a, ["?"])), a, len(ks), verd,
                                          "%s (%s)" % (m.group(1), m.group(2)) if m else "", t.group(1) if t else ""))
w("")

# ---- known ----
if known:
    w("## Known failures")
    w("")
    w("Failing as already explained in `expected/cover.known`. A triage that points at a different case than the "
      "explanation is flagged: the known failure may now hide a new one.")
    w("")
    by = collections.OrderedDict()
    for k, why in known:
        by.setdefault(why, []).append(k)
    for why, ks in by.items():
        flag = []
        m = re.search(r"\b(C\d\d)\b", why)
        for k in ks:
            t = triage.get(k)
            if not (t and m):
                continue
            got = {v.get("case", "").rstrip("?") for v in t["violations"] if v.get("case")}
            if got and m.group(1) not in got:
                flag.append("`%s` triage says %s" % (k, "/".join(sorted(got))))
        w("- %s: %s" % (", ".join("`%s`" % k for k in ks), why[:400]))
        if flag:
            w("  - **check:** " + "; ".join(flag))
    w("")
if kbp:
    w("## Known failures that now pass (fixed?)")
    w("")
    w("Explained failures that did not fail this time: fixed by this binCFI version, or the run did not reach them. "
      "If fixed, remove the line from `expected/cover.known`.")
    w("")
    for k, why in kbp:
        w("- `%s` (%s): %s" % (k, latest[k][2] if k in latest else "not run", why[:300]))
    w("")
if bonly:
    w("## Failing only on the original")
    w("")
    w(", ".join("`%s`" % k for k, _ in bonly) + ": usually environment noise; if it repeats, re-validate with "
      "`./bce cover orig <app>`.")
    w("")

# ---- prewarm ----
ap = tsv(os.path.join(COVER, "auto-prewarm.tsv"))
if ap:
    seen = collections.OrderedDict()
    for r in ap:
        if len(r) > 2:
            seen.setdefault(r[2], r[1])
    w("## Modules prewarming missed")
    w("")
    w("`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when "
      "the protected run was refused them (deny mode; it then prewarmed them) or bincfid rewrote them (wait mode). In deny mode a user would have to prewarm them by hand.")
    w("")
    for m, k in seen.items():
        w("- `%s` (first needed by `%s`)" % (m, k))
    w("")

# ---- repros ----
st = {}
for l in read(os.path.join(RUNS, "repro", "status.txt")).splitlines():
    p = l.split(None, 2)
    if len(p) >= 2:
        st[p[0]] = l
ids = opt.get("--repros", "").split()
if ids and st:
    w("## Failure catalog repros")
    w("")
    w("PRESENT: the catalog failure still reproduces. NOT-SEEN: its signature is absent (fixed, or the repro broke: "
      "read `runs/%s/repro/<id>.txt`)." % V)
    w("")
    w("```")
    for i in ids:
        if i in st:
            w(st[i])
    w("```")
    w("")

w("## Where to look")
w("")
w("- Every verdict: `runs/%s/cover/latest.tsv`; the suite comparison: `runs/%s/%s.diff`; prewarm log: "
  "`runs/%s/cover/cover.log`." % (V, V, SUITE, V))
w("- One scenario: `runs/%s/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); "
  "its work trees stay in `/tmp/bce-cover-%s/res/` when it did not pass." % (V, V))
w("- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth "
  "recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test %s %s` re-compares and "
  "`./bce func %s --report-only` rewrites this report." % (V, SUITE, V))
print("\n".join(out))
