#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/micro/run.sh VARIANT [N] -- per-event costs (mb.c) for the original (VARIANT=orig) or a bce variant.
# The protected mb is rewritten into ov/micro/<VARIANT>/ (libmb.so goes into the variant's store, by build-id).
set -e
V=$1 N=${2:-50000000}; D=$HOME/bincfi-eval/ov/micro
if [ "$V" = orig ]; then exec taskset -c 3 "$D/mb" "$N"; fi
BCV=$V; source "$HOME/bincfi-eval/lib/variant.sh"
mkdir -p "$D/$V"
if [ ! -x "$D/$V/mb" ] || [ "$D/mb" -nt "$D/$V/mb" ]; then
  cp "$D/libmb.so" "$D/$V/libmb.so"
  "$B" rewrite --loader "$LDR" --store "$BINCFI_STORE" -q "$D/mb" -o "$D/$V/mb" 2>&1 | grep -v "^$" | head -3 || true
  "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" -q "$D/$V/libmb.so" > /dev/null 2>&1 || true
fi
unset LD_LIBRARY_PATH
taskset -c 3 "$D/$V/mb" "$N"
