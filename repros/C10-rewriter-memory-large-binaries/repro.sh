#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C10: The Python rewriter's memory and time grow with code size; large modern binaries do not fit
# on a typical 16 GB machine. Heavy: run on an otherwise idle host. The address-space cap (prlimit)
# turns an OOM-kill into a clean failure; set CAP_GB to the RAM you can spare.
source ~/bincfi-eval/repros/common.sh
CAP_GB=${CAP_GB:-11}; LIMIT_MIN=${LIMIT_MIN:-20}
one() {  # $1=binary
  local sz=$(stat -L -c %s $1); local tx=$(readelf -SW $1 | awk '{for(i=1;i<=NF;i++) if($i==".text") print strtonum("0x"$(i+4))}')
  printf "%-28s file %5.1f MB  .text %5.1f MB : " $(basename $1) $(echo "$sz/1048576" | bc -l) $(echo "$tx/1048576" | bc -l)
  /usr/bin/time -f "%e s, peak RSS %M KB, exit %x" prlimit --as=$((CAP_GB<<30)) timeout ${LIMIT_MIN}m \
     $B rewrite --loader $LDR --store $BINCFI_STORE $1 -o $T/out.cfi -q 2>&1 | tail -1
}
hdr "rewrite cost vs. size (cap ${CAP_GB} GB address space, ${LIMIT_MIN} min)"
one $R/usr/bin/redis-server
one $R/usr/sbin/mariadbd
one $R/usr/bin/etcd
one $R/usr/bin/containerd
