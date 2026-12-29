# SPDX-License-Identifier: BSD-2-Clause
# Ablation "jfix": checked indirect jumps (tail calls, jump tables, unlabelled) end with a per-site `jmp`, not the
# routine's `ret $128`. The routine returns to its site normally (the return stack buffer predicts it); the site then
# restores %rsp and jumps through its own `jmp *-136(%rsp)`, which the indirect-branch predictor handles per site,
# like the original jump. Same check, same table lookup. Not production-safe as written: a signal between the
# site's `lea` and `jmp` overwrites the translation (one-instruction window; a real version would close it, e.g.
# with a per-thread slot the signal trampoline saves).
EDITS = [
    ("rewrite/emit.py",
     """            # The routine goes to the target's translation; it does not return here.
            self.out += [*fr.move(a, 136), *self._lookup_call(insn, kind, routine), *fr.restore(a)]""",
     """            # ABLATION jfix: the routine returns here with the translation at (%rsp); the site jumps to it
            self.out += [*fr.move(a, 136), *self._lookup_call(insn, kind, routine)]
            self.out += ["\\tlea 136(%rsp), %rsp", *fr.restore(a), "\\tjmp *-136(%rsp)"]"""),
    ("runtime/lookup.s",
     """	mov	-24(%rsp), %rdx
	.cfi_remember_state
	lea	8(%rsp), %rsp
	.cfi_def_cfa_offset 0			# the site's return address is at %rsp - 8
	ret	$128
	.cfi_restore_state""",
     """	mov	-24(%rsp), %rdx
	ret					# ABLATION jfix: back to the site, which jumps"""),
]
