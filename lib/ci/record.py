#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""lib/ci/record.py KIND ARTIFACTS [--superseded JSON] -- adds a CI run's results to the repository.

KIND is cloud or func. ARTIFACTS holds the run's downloaded artifacts, one directory each, with the job's
runs/<v>/ contents (ci-result.json, FUNCTIONALITY.md, ...). For each PR tested it appends a row to
results/<kind>.tsv, writes the full report to results/reports/<PR>-<kind>.md (Markdown only; logs stay with the
run, 90 days) and renders results/<kind>.md (newest first). Superseded PRs (functionality tests the newest PR
only) get a row of their own. Prints a summary for the job summary page.
"""
import argparse, glob, json, os, re
from datetime import datetime, timezone

EV = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
NAMES = {"cloud": ("cloud.tsv", "cloud.md", "Cloud software coverage (the `cloud` group)"),
         "func": ("functionality.tsv", "functionality.md", "Baseline functionality (the light, heavy and paper groups, and the catalog repros)")}
COLS = ["date", "pr", "merged_at", "sha", "title", "verdict", "passed", "scenarios", "new", "groups", "run", "report"]
ORDER = ["cloud", "light", "heavy", "paper", "repro"]


def pr_link(n):
    return f"[#{n}](https://github.com/bincfi/binCFI/pull/{n})" if n else "-"


def shift(md, by=1):
    """A group's report under the combined one: its headings one level down."""
    return re.sub(r"^(#+) ", lambda m: "#" * (len(m[1]) + by) + " ", md, flags=re.M)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("kind", choices=NAMES)
    ap.add_argument("artifacts")
    ap.add_argument("--superseded", default="[]")
    a = ap.parse_args()
    tsv, md, heading = NAMES[a.kind]
    tsv, md = f"{EV}/results/{tsv}", f"{EV}/results/{md}"
    os.makedirs(f"{EV}/results/reports", exist_ok=True)
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M")

    by_pr = {}
    for f in sorted(glob.glob(f"{a.artifacts}/*/ci-result.json")):
        r = json.load(open(f))
        r["report_md"] = open(os.path.join(os.path.dirname(f), "FUNCTIONALITY.md")).read() \
            if os.path.exists(os.path.join(os.path.dirname(f), "FUNCTIONALITY.md")) else "(no report: the job did not get that far)\n"
        by_pr.setdefault((r["pr"], r["sha"]), []).append(r)

    rows, summary = [], []
    for (pr, sha), rs in sorted(by_pr.items(), key=lambda kv: kv[1][0].get("merged_at", "")):
        rs.sort(key=lambda r: ORDER.index(r["group"]) if r["group"] in ORDER else 99)
        bad = [r for r in rs if not r["verdict"].startswith("PASS")]
        verdict = "PASS" if not bad else "; ".join(f"{r['group']}: {r['verdict']}" for r in bad)
        passed, total = sum(r["passed"] for r in rs), sum(r["scenarios"] for r in rs)
        new = [f"{r['group']}:{n}" if a.kind == "func" else n for r in rs for n in r["new"]]
        groups = "; ".join(f"{r['group']} {r['verdict']} {r['passed']}/{r['scenarios']}" for r in rs)
        name = f"{pr}-{a.kind}" if pr else f"{sha[:7]}-{a.kind}"
        rep = f"results/reports/{name}.md"
        r0 = rs[0]
        with open(f"{EV}/{rep}", "w") as out:
            out.write(f"# {heading}: binCFI {pr_link(pr)} {r0['title']}\n\n")
            out.write(f"- merge commit: [`{sha[:7]}`](https://github.com/bincfi/binCFI/commit/{sha})"
                      f" (merged {r0.get('merged_at') or '-'})\n- verdict: **{verdict}**, {passed} of {total} scenarios PASS\n"
                      f"- CI run: {r0['run_url']} (logs and raw results kept 90 days)\n")
            out.write("\n| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |\n|---|---|---|---|---|---|---|\n")
            for r in rs:
                out.write(f"| {r['group']} | {r['verdict']} | {r['passed']} | {r['scenarios']} | {len(r['new'])} |"
                          f" {r['peak_mem_used_mb']} MB | {r['peak_swap_used_mb']} MB |\n")
            for r in rs:
                out.write(f"\n---\n\n## Group {r['group']}\n\n" + shift(r["report_md"]) if len(rs) > 1 else "\n" + r["report_md"])
        rows.append([now, str(pr), r0.get("merged_at", ""), sha, r0["title"], verdict, str(passed), str(total),
                     " ".join(new) or "-", groups, r0["run_url"], rep])
        summary.append(f"| {pr_link(pr)} | {r0['title']} | `{sha[:7]}` | **{verdict}** | {passed}/{total} |"
                       f" [report](https://github.com/bincfi/bincfi-eval/blob/main/{rep}) |")

    for s in json.loads(a.superseded):
        rows.append([now, str(s["pr"]), s.get("merged_at", ""), s["sha"], s["title"],
                     f"superseded by #{rows[-1][1]}" if rows else "superseded", "0", "0", "-", "-", "-", "-"])

    new_file = not os.path.exists(tsv)
    with open(tsv, "a") as f:
        if new_file:
            f.write("# " + "\t".join(COLS) + "\n")
        for r in rows:
            f.write("\t".join(c.replace("\t", " ").replace("\n", " ") for c in r) + "\n")

    # results/<kind>.md: every row, newest merge first
    allrows = [l.rstrip("\n").split("\t") for l in open(tsv) if l.strip() and not l.startswith("#")]
    allrows.sort(key=lambda r: r[2], reverse=True)
    with open(md, "w") as f:
        f.write(f"# {heading}\n\nOne row per merged binCFI pull request, tested on GitHub's ubuntu-24.04 runners with "
                f"Ubuntu 24.04's packages (`.github/workflows/`, RUNBOOK section 13). Newest merge first.\n\n"
                "| merged | PR | title | commit | verdict | PASS | report | run |\n|---|---|---|---|---|---|---|---|\n")
        for r in allrows:
            d = dict(zip(COLS, r))
            rep = f"[report](reports/{os.path.basename(d['report'])})" if d["report"] != "-" else "-"
            run = f"[run]({d['run']})" if d["run"] != "-" else "-"
            f.write(f"| {d['merged_at'][:16].replace('T', ' ')} | {pr_link(int(d['pr']))} | {d['title']} | `{d['sha'][:7]}` |"
                    f" {d['verdict']} | {d['passed']}/{d['scenarios']} | {rep} | {run} |\n")

    print("| PR | title | commit | verdict | PASS | report |\n|---|---|---|---|---|---|")
    print("\n".join(summary) or "| - | nothing tested | | | | |")
    if a.superseded != "[]":
        print(f"\nSuperseded (not tested by this workflow): {', '.join('#%d' % s['pr'] for s in json.loads(a.superseded))}")


if __name__ == "__main__":
    main()
