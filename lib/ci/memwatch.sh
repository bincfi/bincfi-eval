#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/memwatch.sh LOG [SECONDS] -- samples memory every SECONDS (default 5) into LOG until killed: memory used
# (total - available), swap used, and the largest process. lib/ci/result.py takes the peaks from it.
log=${1:?usage: memwatch.sh LOG [SECONDS]} every=${2:-5}
while :; do
  awk -v t="$(date -u +%T)" '/^MemTotal:/ {mt = $2} /^MemAvailable:/ {ma = $2} /^SwapTotal:/ {st = $2} /^SwapFree:/ {sf = $2}
       END {printf "%s used_mb=%d swap_used_mb=%d avail_mb=%d ", t, (mt - ma) / 1024, (st - sf) / 1024, ma / 1024}' /proc/meminfo >> "$log"
  ps -eo rss=,comm= --sort=-rss 2> /dev/null | awk 'NR == 1 {printf "top=%s:%dMB\n", $2, $1 / 1024}' >> "$log"
  sleep "$every"
done
