#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""lib/ci/pick.py -- which merged binCFI pull requests a CI workflow tests next.

The unit is a merged PR (its merge commit on main), never a single commit. "Newer" means merged later
(`merged_at`), never a higher PR number: #25 was merged before #24.

  pick.py --results results/cloud.tsv --oldest --max 2     the oldest PRs merged after the last tested one
  pick.py --results results/functionality.tsv --newest     the newest such PR; the ones between are superseded
  pick.py ... --pr N | --sha SHA                           one given PR or commit (workflow_dispatch)
  pick.py ... --last-pr N --dry-run                        pretend #N was the last tested; print, write nothing

With no row in the results file yet, only the newest merged PR is picked (no backfill).
Output: a JSON object {"include": [...], "superseded": [...], "count": n}; in GitHub Actions also the step
outputs `matrix`, `superseded` and `count`.
"""
import argparse, json, os, sys, urllib.request

REPO = "bincfi/binCFI"


def api(path):
    req = urllib.request.Request(f"https://api.github.com/{path}", headers={"Accept": "application/vnd.github+json"})
    tok = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if tok:
        req.add_header("Authorization", f"Bearer {tok}")
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def merged_prs():
    """Every PR merged into main, oldest merge first."""
    out, page = [], 1
    while True:
        batch = api(f"repos/{REPO}/pulls?state=closed&base=main&sort=created&direction=desc&per_page=100&page={page}")
        out += [p for p in batch if p.get("merged_at")]
        if len(batch) < 100:
            break
        page += 1
    out.sort(key=lambda p: p["merged_at"])
    return [{"pr": p["number"], "sha": p["merge_commit_sha"], "title": p["title"], "merged_at": p["merged_at"]} for p in out]


def tested(results):
    """PR numbers already in the results file (tested or superseded)."""
    done = set()
    try:
        with open(results) as f:
            for line in f:
                if line.startswith("#") or not line.strip():
                    continue
                cols = line.rstrip("\n").split("\t")
                if len(cols) > 1 and cols[1].isdigit():
                    done.add(int(cols[1]))
    except FileNotFoundError:
        pass
    return done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", required=True)
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--oldest", action="store_true")
    g.add_argument("--newest", action="store_true")
    ap.add_argument("--max", type=int, default=1)
    ap.add_argument("--pr", default="")
    ap.add_argument("--sha", default="")
    ap.add_argument("--last-pr", type=int)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    prs = merged_prs()
    by_num = {p["pr"]: p for p in prs}
    sup = []
    if a.pr:
        n = int(a.pr.lstrip("#"))
        if n not in by_num:
            sys.exit(f"pick: PR #{n} is not a merged PR of {REPO}")
        pick = [by_num[n]]
    elif a.sha:
        pick = [{"pr": 0, "sha": a.sha, "title": f"commit {a.sha[:7]}", "merged_at": ""}]
    else:
        if a.last_pr is not None:
            if a.last_pr not in by_num:
                sys.exit(f"pick: PR #{a.last_pr} is not a merged PR")
            last = by_num[a.last_pr]["merged_at"]
            done = {p["pr"] for p in prs if p["merged_at"] <= last}
        else:
            done = tested(a.results)
        if not done:
            todo = prs[-1:]                      # first run: the newest merged PR only, no backfill
        else:
            last = max(by_num[n]["merged_at"] for n in done if n in by_num)
            todo = [p for p in prs if p["merged_at"] > last and p["pr"] not in done]
        if a.oldest:
            pick = todo[: a.max]
        else:
            pick, sup = todo[-1:], todo[:-1]
    res = {"include": pick, "superseded": sup, "count": len(pick)}
    print(json.dumps(res, indent=1))
    out = os.environ.get("GITHUB_OUTPUT")
    if out and not a.dry_run:
        with open(out, "a") as f:
            f.write(f"matrix={json.dumps({'include': pick})}\n")
            f.write(f"superseded={json.dumps(sup)}\n")
            f.write(f"count={len(pick)}\n")


if __name__ == "__main__":
    main()
