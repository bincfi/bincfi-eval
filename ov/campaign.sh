#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/campaign.sh TAG "VARIANTS" ROUNDS [BENCHES] -- interleaved rounds of ov/bench.sh, then (PERF=1) one profiled
# round per variant. Output: ov/runs/campaign-TAG.txt, lines "<round> <variant> <bench> <bench.sh line>"
# (round "p" = the profiled round; perf data in ov/runs/<variant>/<bench>-<sub>.data).
TAG=$1 VARS=$2 ROUNDS=$3 BENCHES=${4:-"nginx redis mdb pg py"}
OV=$HOME/bincfi-eval/ov; OUTF=$OV/runs/campaign-$TAG.txt
echo "# campaign $TAG: variants=$VARS rounds=$ROUNDS benches=$BENCHES started $(date -Is) load=$(cut -d' ' -f1-3 /proc/loadavg)" >> "$OUTF"
for r in $(seq "$ROUNDS"); do for b in $BENCHES; do for v in $VARS; do
  "$OV/bench.sh" "$v" "$b" 2>/dev/null | grep -E '^[a-zA-Z0-9]+ [a-z]+ ' | sed "s/^/$r $v $b /" >> "$OUTF"
done; done; done
if [ -n "$PERF" ]; then for b in $BENCHES; do for v in $VARS; do
  "$OV/bench.sh" "$v" "$b" perf 2>/dev/null | grep -E '^[a-zA-Z0-9]+ [a-z]+ ' | sed "s/^/p $v $b /" >> "$OUTF"
done; done; fi
echo "# done $(date -Is)" >> "$OUTF"
