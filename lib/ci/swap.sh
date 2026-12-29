#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# lib/ci/swap.sh GB [MIN_GB] -- CI only: replaces the runner's swap with a GB-sized swap file on the filesystem
# with the most free space (/mnt if present, else /), keeping KEEP_GB (default 10) of that disk free for the job.
# If the disk cannot hold GB, the file is made smaller and the shortfall is said in the log and the job summary;
# below MIN_GB (default 0) it stops: a job that needs that much (paper: libLLVM's rewrite, about 18 GB, swap
# counting) must not start on a machine that cannot hold it.
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "swap: CI only (GITHUB_ACTIONS is not true); nothing done" >&2; exit 2; }
want=${1:?usage: swap.sh GB [MIN_GB]} min=${2:-0} keep=${KEEP_GB:-10}
note() { echo "== swap: $*"; [ -n "${GITHUB_STEP_SUMMARY:-}" ] && echo "- swap: $*" >> "$GITHUB_STEP_SUMMARY"; return 0; }
echo "== swap before:"; swapon --show || true
# the image's swap files go (a swap partition, if any, stays)
for f in $(swapon --show=NAME,TYPE --noheadings 2>/dev/null | awk '$2 == "file" {print $1}'); do sudo swapoff "$f"; sudo rm -f "$f"; done
best=/ bestfree=0
for d in /mnt /; do
  [ -d "$d" ] || continue
  f=$(df -BG --output=avail "$d" | tail -1 | tr -dc 0-9)
  [ "$f" -gt "$bestfree" ] && { best=$d; bestfree=$f; }
done
size=$want; [ $((bestfree - keep)) -lt "$size" ] && size=$((bestfree - keep))
if [ "$size" -lt "$min" ]; then
  note "STOP: needs at least ${min} GB of swap, but $best has only ${bestfree} GB free (${keep} GB kept for the job)"; exit 1; fi
[ "$size" -lt "$want" ] && note "made ${size} GB, not the ${want} GB asked: $best has ${bestfree} GB free (${keep} GB kept for the job)"
[ "$size" -le 0 ] && { note "none: no disk room"; exit 0; }
file=${best%/}/bce.swap
sudo fallocate -l "${size}G" "$file" 2> /dev/null || sudo dd if=/dev/zero of="$file" bs=1M count=$((size * 1024)) status=none
sudo chmod 600 "$file"; sudo mkswap -q "$file"; sudo swapon "$file"
note "${size} GB swap file at $file; $(free -m | awk '/Mem:/ {m = $2} /Swap:/ {s = $2} END {printf "RAM %.1f GB + swap %.1f GB", m / 1024, s / 1024}')"
swapon --show; free -m
