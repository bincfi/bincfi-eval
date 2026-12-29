# SPDX-License-Identifier: BSD-2-Clause
import collections, statistics, sys
d=collections.defaultdict(list); order=[]
for l in open(sys.argv[1]):
    p=l.split()
    if len(p)>=4:
        try: val=float(p[-1])
        except: continue
        k=" ".join(p[2:-1])
        if k not in order: order.append(k)
        d[(k,p[1])].append(val)
for k in order:
    o=d[(k,'orig')]; c=d[(k,'cfi')]
    if o and c: print(f"{k:22s} orig {statistics.median(o):11.1f}  cfi {statistics.median(c):11.1f}  ratio {statistics.median(c)/statistics.median(o):.2f}")
