#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# ov/buildvars.sh "NAME:patch+patch ..." -- make and build ablation variants one after another (cores 16-19, nice)
cd "$HOME/bincfi-eval"
for spec in $1; do n=${spec%%:*}; p=${spec#*:}
  echo "=== $n ($p) $(date +%T)"
  [ -e "variants/$n.conf" ] || ./ov/mkvariant.sh "$n" ${p//+/ } || { echo "MKFAIL $n"; continue; }
  ./bce build "$n" nginx redis mariadb pg python 2>&1 | tail -12
  echo "=== $n built $(date +%T)"
done
