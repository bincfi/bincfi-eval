# SPDX-License-Identifier: BSD-2-Clause
# Shared setup for every repro. Paths point at my private eval tree; nothing is installed system-wide.
#   BCV=<variant> picks the binCFI build: snap (default; 4c74ccc), tip (8a9fd75), or any `bce add` variant.
#   lib/variant.sh resolves it to $B (bincfi CLI), $LDR (loader, short symlink: PT_INTERP <= 27 bytes),
#   $BINCFI_STORE, and the protected binaries ($NGINX_CFI, $PHP_CFI, $REDIS_CFI, ...; built by `bce build`).
#   BINCFI_UNINSTRUMENTED=deny (the supported mode); $R = Ubuntu 24.04 packages extracted with dpkg -x.
#   (Previous version, snap/tip only: common.sh.2026-12-23.)
BCV=${BCV:-snap}
[ "$BCV" = orig ] && { echo "repros need a protected variant (BCV=snap|tip|<name>)" >&2; exit 2; }
source ~/bincfi-eval/lib/variant.sh || exit 2
T=$(mktemp -d /tmp/bcrepro.XXXXXX)
trap 'rm -rf "$T"' EXIT
hdr() { printf '\n===== %s =====\n' "$*"; }
echo "# binCFI variant: $BCV ($(git -C "$(dirname "$(dirname "$(dirname "$B")")")" log --oneline -1 2>/dev/null || echo "$COMMIT"))"
