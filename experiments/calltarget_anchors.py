# SPDX-License-Identifier: BSD-2-Clause
"""Experiment (outside the binCFI repo): iterate the analysis, adding as anchors the targets of direct
calls made by instructions already reachable from anchors (evidence from proven code, no symbols needed),
until nothing new appears. Generic: no language-, compiler- or version-specific pattern.
usage: <tip venv python> calltarget_anchors.py <bincfi args...>"""
import sys
import bincfi.analysis.module as M
from bincfi.disasm.insn import Flow
from bincfi.cli import main

import os
MODE = os.environ.get("CT_MODE", "reachable")  # reachable | decoded
_orig = M.analyze

def analyze(image, extra_anchors=frozenset()):
    extra = set(extra_anchors)
    for rnd in range(50):
        a = _orig(image, frozenset(extra))
        gaps = a.dis.gaps
        new = set()
        src = a.reachable if MODE == "reachable" else [i.addr for i in a.dis.insns]
        for addr in src:
            i = a.dis.at(addr)
            if i is not None and i.flow == Flow.CALL and not i.indirect and i.target is not None:
                t = i.target
                if image.in_code(t) and any(g.start <= t < g.end for g in gaps) and t not in extra:
                    new.add(t)
        sys.stderr.write(f"[experiment] round {rnd}: {len(a.dis.insns)} insns, {len(gaps)} gaps, {len(new)} new call-target anchors\n")
        if not new:
            return a
        extra |= new
    return a

M.analyze = analyze
sys.exit(main(sys.argv[1:]))
