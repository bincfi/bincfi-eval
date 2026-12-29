#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/mkvariant.sh NAME PATCH... -- a bce variant built from m5d's source (v/m5d/src, itself a clone of 2fe96d9) plus
# ablation patches (ov/patches/<PATCH>.py). Clones from the local clone, never from the binCFI repo.
# Then: ./bce build NAME nginx redis mariadb pg python
set -e
N=$1; shift
EV=$HOME/bincfi-eval V=$EV/v/$N L=$HOME/bce-$N
[[ $N =~ ^[a-z0-9]{1,7}$ ]] || { echo "name: 1-7 chars"; exit 1; }
[ -e "$V" ] || [ -e "$EV/variants/$N.conf" ] || [ -e "$L" ] && { echo "$N exists"; exit 1; }
git clone -q --no-hardlinks "$EV/v/m5d/src" "$V/src"
git -C "$V/src" -c advice.detachedHead=false checkout -q 2fe96d9
python3 -I "$EV/ov/patches/apply.py" "$V/src" "$@"
( cd "$V/src" && "$(command -v uv || echo "$HOME/.local/bin/uv")" sync -q )
mkdir -p "$V/loader" "$V/store" "$V/cfi"
"$V/src/.venv/bin/bincfi" install-loader --dest "$V/loader/ld-bincfi.so" 2>&1 | tail -2
ln -sfn "$V/loader/ld-bincfi.so" "$L"
cat > "$EV/variants/$N.conf" <<EOF
# m5d (2fe96d9) + ablation patches: $*  (made by ov/mkvariant.sh, $(date -Is)); see ov/patches/*.py
COMMIT=2fe96d9+$(echo "$@" | tr ' ' '+')
B=\$EV/v/$N/src/.venv/bin/bincfi LDR=\$HOME/bce-$N BINCFI_STORE=\$EV/v/$N/store C=\$EV/v/$N/cfi
REWRITE_FLAGS=""
RUN_ENV=""
EOF
echo "== variant $N ready: ./bce build $N nginx redis mariadb pg python"
