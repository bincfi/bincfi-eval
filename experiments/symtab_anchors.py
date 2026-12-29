# SPDX-License-Identifier: BSD-2-Clause
"""Experiment (outside the binCFI repo): run the bincfi CLI with .symtab FUNC symbols added to the
strong anchors. Generic ELF information, nothing language- or version-specific.
usage: <tip venv python> symtab_anchors.py <bincfi args...>"""
import sys
import bincfi.analysis.module as M
from bincfi.cli import main

_orig = M.strong_anchors

def strong_anchors(image, eh):
    out = _orig(image, eh)
    extra = {s.value for s in image.static_symbols
             if s.type in ("STT_FUNC", "STT_GNU_IFUNC") and s.defined and s.size > 0 and image.in_code(s.value)}
    sys.stderr.write(f"[experiment] strong anchors {len(out)} + symtab {len(extra - out)}\n")
    return out | extra

M.strong_anchors = strong_anchors
sys.exit(main(sys.argv[1:]))
