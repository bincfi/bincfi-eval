#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/diag.sh VARIANT ROUNDS APP[/SCENARIO]... -- a diagnostic run on the CI runner (func.yml's `scenarios`
# input; never recorded): each round runs the scenarios with `bce cover orig` (the original against itself: is the
# scenario repeatable on this machine?) and `bce cover VARIANT` (the original against the protected program), and
# keeps that round's results, binCFI lines with their senders (syslog.procs) and screenshots in
# runs/VARIANT/diag/<round>/<orig|VARIANT>/. Prints a Markdown table of the verdicts.
set -uo pipefail
v=$1 n=$2; shift 2
EV=~/bincfi-eval; cd "$EV" || exit 2
rows=()
for r in $(seq "$n"); do
  for w in orig "$v"; do
    echo "== diag round $r of $n: bce cover $w $*"
    rt=runs/$w/cover/results.tsv; k=$( [ -f "$rt" ] && wc -l < "$rt" || echo 0)
    ./bce cover "$w" "$@"
    d=runs/$v/diag/$r/$w; mkdir -p "$d"
    for s in "$@"; do a=${s%%/*}
      [ -d "runs/$w/cover/$a" ] && cp -a "runs/$w/cover/$a" "$d/"
      [ -d "/tmp/bce-cover-$w/res/$a" ] && ( cd "/tmp/bce-cover-$w/res" && find "$a" -name '*.png' -size -3M -print0 | xargs -0r cp --parents -t "$EV/$d" )
    done
    # this round's verdicts: the lines it added to results.tsv
    while IFS=$'\t' read -r _ sc st _ _ _ note; do rows+=("| $r | $w | $sc | $st | ${note:-} |"); done < <(tail -n +$((k + 1)) "$rt")
  done
done
echo "| round | variant | scenario | verdict | note |"; echo "|---|---|---|---|---|"; printf '%s\n' "${rows[@]}"
