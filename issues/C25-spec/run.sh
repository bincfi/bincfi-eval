#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# Speculation check for the C25 plan (flush+reload; no perf counters in WSL2). Train a site 32 times to gadget A,
# then call it once with B while the pointer is flushed; count how often A's probe line got cached.
# usage: ./run.sh [CPU] [TRIALS]      (2 = a P-core, 16 = an E-core on the i7-13650HX)
set -e; cd "$(dirname "$0")"
gcc -O2 -fcf-protection=none -o spec spec.c sites.s
taskset -c "${1:-2}" ./spec all "${2:-2000}"
