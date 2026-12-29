# SPDX-License-Identifier: BSD-2-Clause
# source me
export EV=$HOME/bincfi-eval
export B="$EV/snap/.venv/bin/bincfi"
export LDR=$HOME/bce-ld
export BINCFI_STORE=$EV/store
export BINCFI_UNINSTRUMENTED=deny
export R=$EV/root
bc_rewrite() { "$B" rewrite --loader "$LDR" --store "$BINCFI_STORE" "$@"; }
bc_prewarm() { "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" "$@"; }
bc_run() { "$B" run --loader "$LDR" --store "$BINCFI_STORE" "$@"; }
