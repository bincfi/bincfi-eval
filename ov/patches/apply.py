#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""apply.py SRC PATCH... -- apply ablation patches (ov/patches/<name>.py, each a list EDITS of (file, old, new))
to a binCFI source tree SRC (a copy under ~/bincfi-eval/v/<variant>/src, never the binCFI repo). Every `old` must
occur exactly once when its edit is applied; otherwise nothing is written."""
import importlib.util, sys
from pathlib import Path

src = Path(sys.argv[1]).resolve()
assert "/bincfi-eval/v/" in str(src), "patches go only into copies under ~/bincfi-eval/v/"
files = {}
for name in sys.argv[2:]:
    spec = importlib.util.spec_from_file_location(name, Path(__file__).parent / f"{name}.py")
    mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    for rel, old, new in mod.EDITS:
        p = src / "src" / "bincfi" / rel
        text = files.get(p) or p.read_text()
        n = text.count(old)
        if n != 1:
            sys.exit(f"{name}: {rel}: expected one match, found {n}:\n{old[:200]}")
        files[p] = text.replace(old, new)
for p, t in files.items():
    p.write_text(t)
print(f"applied {' '.join(sys.argv[2:])} to {src} ({len(files)} files)")
