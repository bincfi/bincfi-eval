# SPDX-License-Identifier: BSD-2-Clause
# Ablation "ncr" (no code read): the call stub passes R'-R to __bincfi_ss_push on the stack (`pushq $imm32`) instead
# of the push routine reading the stub's `subq` immediate through its return address (`movslq 4(%rdx)`: a data read
# of a code line, i.e. an L1d/dTLB miss per distinct call site in a big binary). The push routine writes R into the
# return slot itself (the stub's `subq` is gone) and ends with `ret $8`. Same checks, same shadow-stack contents;
# the stub writes 8 bytes lower (F-48), so RW-7's parking moves to F-56. The stub is 15 bytes instead of 18 (imm32
# push) or 12 (imm8). Measurement only.
EDITS = [
    ("rewrite/emit.py",
     """        stub = [f".Lk_{a:x}:", "\\tcall __bincfi_ss_push", SUBQ_RSP_IMM32, f"\\t.long {delta}"]""",
     """        # ABLATION ncr: R' - R on the stack; the push routine sets the return slot and pops it (ret $8)
        stub = [f".Lk_{a:x}:", f"\\tpushq ${delta}", "\\t.cfi_def_cfa_offset 16", "\\tcall __bincfi_ss_push",
                "\\t.cfi_def_cfa_offset 8"]"""),
    ("rewrite/emit.py",
     """IC_PARK = 48""",
     """IC_PARK = 56  # ABLATION ncr: the stub now writes down to F-48"""),
    ("runtime/lookup.s",
     """	mov	8(%rsp), %rcx			# R'
	mov	%gs:BINCFI_SS_TWIN, %rdx
	mov	%rcx, (%rax,%rdx)
	mov	(%rsp), %rdx
	movslq	4(%rdx), %rdx			# the stub's subq immediate: R' - R, as subq extends it
	sub	%rdx, %rcx
	mov	%rcx, (%rax)			# R
	mov	-8(%rsp), %rax
	mov	-16(%rsp), %rcx
	mov	-24(%rsp), %rdx
	ret
""",
     """	mov	16(%rsp), %rcx			# R' (ABLATION ncr: 8(%rsp) = R' - R, pushed by the stub)
	mov	%gs:BINCFI_SS_TWIN, %rdx
	mov	%rcx, (%rax,%rdx)
	sub	8(%rsp), %rcx			# R
	mov	%rcx, (%rax)
	mov	%rcx, 16(%rsp)			# the return slot := R (was the stub's subq)
	mov	-8(%rsp), %rax
	mov	-16(%rsp), %rcx
	mov	-24(%rsp), %rdx
	ret	$8
"""),
]
