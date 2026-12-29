#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""lib/ci/result.py VARIANT GROUP EXIT -- one CI job's result as runs/<v>/ci-result.json (read by record.py).

EXIT is `bce func`'s exit status: 0 no new failure, 1 new failures, 2 or 3 could not run. The environment
gives the PR (PR, SHA, TITLE, MERGED_AT), the run's URL (RUN_URL) and the memory watch (MEMLOG, OOM).
"""
import json, os, re, sys
from collections import Counter

v, group, rc = sys.argv[1], sys.argv[2], int(sys.argv[3])
EV = os.path.expanduser("~/bincfi-eval")
R = f"{EV}/runs/{v}"
suite = "cover" if group == "all" else f"cover-{group}"

counts = Counter()
try:
    for line in open(f"{R}/cover/latest.tsv"):
        c = line.rstrip("\n").split("\t")
        if len(c) > 2:
            counts[c[2]] += 1
except FileNotFoundError:
    pass

new, known, flaky, section = [], [], [], None
try:
    for line in open(f"{R}/{suite}.diff"):
        if line.startswith("## "):
            section = line.split(":")[0][3:]
            continue
        if line.strip() and not line.startswith("#"):
            {"NEW": new, "KNOWN": known, "FLAKY": flaky}.get(section, []).append(line.split("\t")[0].strip())
except FileNotFoundError:
    pass

peak_used = peak_swap = 0
try:
    for line in open(os.environ.get("MEMLOG", f"{R}/mem.log")):
        m = re.search(r"used_mb=(\d+) swap_used_mb=(\d+)", line)
        if m:
            peak_used = max(peak_used, int(m[1]))
            peak_swap = max(peak_swap, int(m[2]))
except FileNotFoundError:
    pass

oom = os.environ.get("OOM", "").strip()
total = sum(counts.values())
# the scenarios the group defines: an app whose program is missing is skipped before any verdict is recorded
import subprocess
count = ('source lib/cover.sh; for a in $(cv_expand %s); do ( source cover/$a.sh; declare -F | grep -c " sc_" ); done'
         % group)   # as cover.sh counts them: the sc_ functions an app file defines
expected = 0 if group == "repro" else sum(
    int(n) for n in subprocess.run(["bash", "-c", count], cwd=EV, env={**os.environ, "EV": EV},
                                   capture_output=True, text=True).stdout.split())
if expected and total < expected:
    counts["SKIP"] += expected - total
    total = expected
if oom:
    verdict = f"OOM ({oom})"
elif rc == 0 and counts.get("SKIP", 0):
    # the eval machine skips nothing: a SKIP here means the runner lacks a program (bootstrap.sh is incomplete)
    verdict = f"INCOMPLETE ({counts['SKIP']} skipped)"
elif rc == 0:
    verdict = "PASS" if not known else "PASS (known failures only)"
elif rc == 1:
    verdict = f"NEW FAILURES {len(new)}"
else:
    verdict = f"COULD NOT RUN (bce func exit {rc})"
res = {
    "group": group, "variant": v, "exit": rc, "verdict": verdict,
    "pr": int(os.environ.get("PR") or 0), "sha": os.environ.get("SHA", ""), "title": os.environ.get("TITLE", ""),
    "merged_at": os.environ.get("MERGED_AT", ""), "run_url": os.environ.get("RUN_URL", ""),
    "counts": dict(counts), "scenarios": total, "passed": counts.get("PASS", 0), "skipped": counts.get("SKIP", 0),
    "new": new, "known": known, "flaky": flaky,
    "peak_mem_used_mb": peak_used, "peak_swap_used_mb": peak_swap, "oom": oom,
}
with open(f"{R}/ci-result.json", "w") as f:
    json.dump(res, f, indent=1)
print(json.dumps({k: res[k] for k in ("group", "verdict", "scenarios", "passed", "new")}))
