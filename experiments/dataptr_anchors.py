# SPDX-License-Identifier: BSD-2-Clause
"""Experiment (outside the binCFI repo): anchors from code-pointer constants in data. Every aligned
pointer-sized word in a non-executable loaded segment (plus the relocation-resolved pointer, for PIE)
whose value falls inside a disassembly gap is tried as an anchor; it is kept only if decoding from it
reaches a terminator (jmp/ret/hlt) without an invalid instruction. Iterate until no gap shrinks.
Generic: the paper's own rule that a code-pointer constant is a possible target, applied to gaps.
usage: <tip venv python> dataptr_anchors.py <bincfi args...>"""
import sys, struct
import bincfi.analysis.module as M
from bincfi.disasm.insn import make_decoder, from_capstone, TERMINATORS
from bincfi.cli import main

_orig = M.analyze

def decodes_cleanly(image, md, addr, limit=4096):
    try:
        code = image.read(addr, limit)
    except Exception:
        return False
    pos = 0
    for ci in md.disasm(code, addr):
        if ci.address != addr + pos:
            return False
        pos += ci.size
        if ci.mnemonic in ("jmp", "ret", "hlt", "ud2", "int3") or ci.mnemonic.startswith("ret"):
            return True
    return False

def candidates(image):
    out = set()
    for seg in image.load_segments:
        if seg.executable:
            continue
        start = (seg.vaddr + 7) & ~7
        try:
            blob = image.read(start, seg.vaddr + seg.filesz - start)
        except Exception:
            continue
        for off in range(0, len(blob) - 7, 8):
            v = struct.unpack_from("<Q", blob, off)[0]
            if v and image.in_code(v):
                out.add(v)
            p = image.pointer_at(start + off)
            if p and image.in_code(p):
                out.add(p)
    return out

def analyze(image, extra_anchors=frozenset()):
    import capstone
    md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
    cands = candidates(image)
    extra = set(extra_anchors)
    weak = set()          # anchors that came from data words: dropped when they conflict
    rejected = set()
    for rnd in range(40):
        a = _orig(image, frozenset(extra))
        gaps = a.dis.gaps
        # conflict rule: a weak anchor inside or right at the end of a gap made by an anchor
        # conflict ("instruction crossing an anchor") loses against the decoded stream
        bad = {c for c in weak for g in gaps if "crossing an anchor" in g.reason and g.start <= c <= g.end}
        if bad:
            sys.stderr.write(f"[experiment] round {rnd}: dropping {len(bad)} conflicting data-pointer anchors {[hex(b) for b in sorted(bad)][:5]}\n")
            weak -= bad; extra -= bad; rejected |= bad
            continue
        new = {c for c in cands if c not in extra and c not in rejected and any(g.start <= c < g.end for g in gaps) and decodes_cleanly(image, md, c)}
        weak |= new
        sys.stderr.write(f"[experiment] round {rnd}: {len(a.dis.insns)} insns, gaps {[(hex(g.start), hex(g.end)) for g in gaps][:4]}, {len(new)} new data-pointer anchors\n")
        if not new:
            return a
        extra |= new
    return a

M.analyze = analyze
sys.exit(main(sys.argv[1:]))
