# SPDX-License-Identifier: BSD-2-Clause
"""procs(sids): [(pid, stat fields after the comm)] of every process in the sessions and of their descendants."""
import os


def procs(sids):
    st = {}
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            s = open(f"/proc/{p}/stat").read()
        except OSError:
            continue
        st[p] = s[s.rindex(")") + 2:].split()
    keep = {p for p, f in st.items() if int(f[3]) in sids}
    grow = True
    while grow:
        grow = False
        for p, f in st.items():
            if p not in keep and f[1] in keep:
                keep.add(p); grow = True
    return [(p, st[p]) for p in sorted(keep, key=int)]
