# SPDX-License-Identifier: BSD-2-Clause
# Ablation "noss": no shadow stack. Direct calls are plain `call f'` (the translated return address R' stays on the
# stack), indirect calls are checked by __bincfi_icall and then made with a plain `call *`, returns are plain `ret`.
# M5d's hooks (setjmp/longjmp/contexts/eh_return) are dropped; `push; ret` jumps keep their check. Because return
# addresses on the stack are now translations, everything that jumps to a saved return address (longjmp, contexts,
# unwinder landing pads) gets a translated address: the cross-module dispatcher lets an address inside a rewritten
# module's binCFI segment through. The signal restorer the handler returns to is written as its translation into the
# frame (and no restorer entry is pushed); the vDSO trampoline returns with a plain `ret`.
# What remains = forward-edge checks + translation: this is "M5d minus backward-edge protection".
EDITS = [
    ("rewrite/emit.py",
     """            self.stats.kinds["call"] += 1
            self._call_with_stub(insn, [f"\\tjmp {target}"])""",
     """            self.stats.kinds["call"] += 1
            self.out.append(f"\\tcall {target}")  # ABLATION noss: plain call, R' on the stack"""),
    ("rewrite/emit.py",
     """        if kind is BranchKind.IC:
            # The operand is read in the stub, after the call pushed R': %rsp is 8 lower.
            self.stats.kinds["icall"] += 1""",
     """        if kind is BranchKind.IC:  # ABLATION noss: check, then a plain `call *` to the translation
            self.stats.kinds["icall"] += 1
            a, fr = insn.addr, self.frames
            self.out += [f"\\tpushq {_branch_operand(insn)}", *fr.save(a), *fr.move(a, 8), *self._lookup_call(insn, kind, "icall")]
            self.out += ["\\tlea 8(%rsp), %rsp", *fr.restore(a), "\\tcall *-8(%rsp)"]
            return
        if kind is BranchKind.IC:
            # The operand is read in the stub, after the call pushed R': %rsp is 8 lower."""),
    ("rewrite/emit.py",
     """        self.stats.kinds["ret"] += 1
        a, fr = insn.addr, self.frames
        dead = fr.dead_slots(a)""",
     """        self.stats.kinds["ret"] += 1
        a, fr = insn.addr, self.frames
        if self.anchors.rets.get(a) is None:  # ABLATION noss: a plain ret to R'
            self._raw(insn)
            return
        dead = fr.dead_slots(a)"""),
    ("rewrite/emit.py",
     """        self.out.append(f"\\tcall {kind or '__bincfi_ret'}")""",
     """        self.out.append(f"\\tcall {'__bincfi_ret_jump' if kind == RET_CTX else kind}")  # ABLATION noss"""),
    ("rewrite/emit.py",
     """        self.anchors = find_anchors(analysis)""",
     """        self.anchors = find_anchors(analysis)
        self.anchors.before.clear()  # ABLATION noss: no shadow stack hooks
        self.anchors.after.clear()"""),
    ("runtime/ldso/rt.c",
     """    if (!r && cls != CLS_CALL) r = mtt_lookup(&m, target, m.mtt_ret, m.ret_log2);
    return r;""",
     """    if (!r && cls != CLS_CALL) r = mtt_lookup(&m, target, m.mtt_ret, m.ret_log2);
    /* ABLATION noss: saved return addresses are translations; let an address in a binCFI segment through */
    if (!r && m.hdr && target - m.base >= ((const struct hdr *)(m.base + m.hdr))->segment) r = target;
    return r;"""),
    ("runtime/ldso/rt.c",
     """    gs_set(SS_SSP, ssp - 24); /* first: a signal while the frame is written goes below it */
    wr(ssp - 8, ssp | SS_MARK);
    wr(ssp - 8 + tw, *rip);
    wr(ssp - 16, gs_get(SS_PEND) | SS_MARK);
    wr(ssp - 16 + tw, gs_get(SS_SAVED));
    wr(ssp - 24, restorer);
    wr(ssp - 24 + tw, rx);""",
     """    gs_set(SS_SSP, ssp - 16); /* ABLATION noss: no restorer entry; the handler's plain ret goes to rx */
    wr(ssp - 8, ssp | SS_MARK);
    wr(ssp - 8 + tw, *rip);
    wr(ssp - 16, gs_get(SS_PEND) | SS_MARK);
    wr(ssp - 16 + tw, gs_get(SS_SAVED));
    uc[-1] = rx;"""),
    ("runtime/ldso/rt.s",
     """	call	__bincfi_ret
	.byte	0x0f, 0x1f, 0x80		# nopl: the site, for a violation report
	.long	.Lbincfi_vdso_common-__bincfi_base
	ret""",
     """	ret					# ABLATION noss"""),
]
