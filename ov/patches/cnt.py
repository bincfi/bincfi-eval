# SPDX-License-Identifier: BSD-2-Clause
# Instrumentation "cnt" (not an ablation): count every binCFI event, per module, in two extra pages at the end of
# the module's data segment (u64 slots; ov/cnt.py reads them from /proc/PID/mem). Plain `incq`: exact in a
# single-threaded process, approximate (lost updates) in a multi-threaded one. Timing of this variant is meaningless.
# Slots: 0 call (push), 1 ret, 2 icall, 3 plt, 4 tail, 5 jtab, 6 ij, 7 ret_jump/ctx,
#        18 icall->dispatcher, 19 plt->dispatcher, 20 tail->disp, 21 jtab->disp, 22 ij->disp, 23 ret_jump->disp,
#        14 extra hash probes (collisions), 13 hooked syscalls
EDITS = [
    ("rewrite/rewriter.py",
     """        layout = plan_layout(a, data_pages=1 + ldso.STATE_PAGES)
        rt = ldso.prepare(a, state=layout.data + ldso.PAGE)""",
     """        layout = plan_layout(a, data_pages=3 + ldso.STATE_PAGES)  # cnt: +2 pages, the counters
        rt = ldso.prepare(a, state=layout.data + ldso.PAGE)"""),
    ("rewrite/rewriter.py",
     """        layout = plan_layout(a, data_pages=1 + ldso.STATE_PAGES)
        rt = ldso.prepare_static(a, state=layout.data + ldso.PAGE)
    else:
        layout = plan_layout(a)""",
     """        layout = plan_layout(a, data_pages=3 + ldso.STATE_PAGES)
        rt = ldso.prepare_static(a, state=layout.data + ldso.PAGE)
    else:
        layout = plan_layout(a, data_pages=3)  # cnt"""),
    ("rewrite/emit.py",
     """            f"\\t.set __bincfi_link_ss, __bincfi_base+{self.layout.data + 80:#x}",""",
     """            f"\\t.set __bincfi_link_ss, __bincfi_base+{self.layout.data + 80:#x}",
            f"\\t.set __bincfi_cnt, __bincfi_base+{self.layout.data + self.layout.data_size - 2 * PAGE:#x}",  # cnt"""),
    # collisions in the MTT probe loop (the next instruction sets the flags again)
    ("runtime/lookup.s",
     """	je	\\bad
	add	$1, %edx""",
     """	je	\\bad
	incq	__bincfi_cnt+8*14(%rip)
	add	$1, %edx"""),
    # plt/icall: count at entry, and their dispatcher calls
    ("runtime/lookup.s",
     """.macro BINCFI_BOUNDARY name, kind, table, shift, mask, slot
	.type	\\name, @function
\\name:
	.cfi_startproc
	mov	%rax, -8(%rsp)""",
     """.macro BINCFI_BOUNDARY name, kind, table, shift, mask, slot, c
	.type	\\name, @function
\\name:
	.cfi_startproc
	incq	__bincfi_cnt+8*\\c(%rip)
	mov	%rax, -8(%rsp)"""),
    ("runtime/lookup.s",
     """.Lbother\\@:
	BINCFI_OTHER \\slot, .Lbbad\\@""",
     """.Lbother\\@:
	incq	__bincfi_cnt+8*(16+\\c)(%rip)
	BINCFI_OTHER \\slot, .Lbbad\\@"""),
    ("runtime/lookup.s",
     """	BINCFI_BOUNDARY __bincfi_plt, .Lbincfi_kind_plt, __bincfi_mtt_call, __bincfi_call_shift, __bincfi_call_mask, __bincfi_link_call
	BINCFI_BOUNDARY __bincfi_icall, .Lbincfi_kind_icall, __bincfi_mtt_call, __bincfi_call_shift, __bincfi_call_mask, __bincfi_link_call""",
     """	BINCFI_BOUNDARY __bincfi_plt, .Lbincfi_kind_plt, __bincfi_mtt_call, __bincfi_call_shift, __bincfi_call_mask, __bincfi_link_call, 3
	BINCFI_BOUNDARY __bincfi_icall, .Lbincfi_kind_icall, __bincfi_mtt_call, __bincfi_call_shift, __bincfi_call_mask, __bincfi_link_call, 2"""),
    # jumps: count after the flags are saved
    ("runtime/lookup.s",
     """.macro BINCFI_JUMP name, kind, slot, both
	.type	\\name, @function
\\name:
	.cfi_startproc
	mov	%rax, -8(%rsp)
	mov	%rcx, -16(%rsp)
	mov	%rdx, -24(%rsp)
	lahf					# SF ZF AF PF CF -> %ah
	seto	%al				# OF -> %al
	mov	%rax, -32(%rsp)""",
     """.macro BINCFI_JUMP name, kind, slot, both, c
	.type	\\name, @function
\\name:
	.cfi_startproc
	mov	%rax, -8(%rsp)
	mov	%rcx, -16(%rsp)
	mov	%rdx, -24(%rsp)
	lahf					# SF ZF AF PF CF -> %ah
	seto	%al				# OF -> %al
	mov	%rax, -32(%rsp)
	incq	__bincfi_cnt+8*\\c(%rip)"""),
    ("runtime/lookup.s",
     """.Ljother\\@:					# another module: the dispatcher's translation
	BINCFI_OTHER \\slot, .Ljbad\\@""",
     """.Ljother\\@:					# another module: the dispatcher's translation
	incq	__bincfi_cnt+8*(16+\\c)(%rip)
	BINCFI_OTHER \\slot, .Ljbad\\@"""),
    ("runtime/lookup.s",
     """	BINCFI_JUMP __bincfi_tail, .Lbincfi_kind_tail, __bincfi_link_call, 0
	BINCFI_JUMP __bincfi_jtab, .Lbincfi_kind_jtab, __bincfi_link_call, 0
	BINCFI_JUMP __bincfi_ij, .Lbincfi_kind_ij, __bincfi_link_ijmp, 1""",
     """	BINCFI_JUMP __bincfi_tail, .Lbincfi_kind_tail, __bincfi_link_call, 0, 4
	BINCFI_JUMP __bincfi_jtab, .Lbincfi_kind_jtab, __bincfi_link_call, 0, 5
	BINCFI_JUMP __bincfi_ij, .Lbincfi_kind_ij, __bincfi_link_ijmp, 1, 6"""),
    # returns, pushes, push;ret jumps, syscall hooks
    ("runtime/lookup.s",
     """__bincfi_ret:
	.cfi_startproc
	mov	%rax, -8(%rsp)""",
     """__bincfi_ret:
	.cfi_startproc
	incq	__bincfi_cnt+8*1(%rip)
	mov	%rax, -8(%rsp)"""),
    ("runtime/lookup.s",
     """__bincfi_ss_push:
	.cfi_startproc
	mov	%rax, -8(%rsp)""",
     """__bincfi_ss_push:
	.cfi_startproc
	incq	__bincfi_cnt+8*0(%rip)
	mov	%rax, -8(%rsp)"""),
    ("runtime/lookup.s",
     """__bincfi_ret_jump:
	.cfi_startproc
	mov	%rax, -8(%rsp)""",
     """__bincfi_ret_jump:
	.cfi_startproc
	incq	__bincfi_cnt+8*7(%rip)
	mov	%rax, -8(%rsp)"""),
    ("runtime/lookup.s",
     """.Lrj_other:
	BINCFI_OTHER __bincfi_link_ijmp, .Lrj_bad""",
     """.Lrj_other:
	incq	__bincfi_cnt+8*23(%rip)
	BINCFI_OTHER __bincfi_link_ijmp, .Lrj_bad"""),
    ("runtime/lookup.s",
     """__bincfi_syscall:
	.cfi_startproc
	cmp	$56, %eax""",
     """__bincfi_syscall:
	.cfi_startproc
	incq	__bincfi_cnt+8*13(%rip)
	cmp	$56, %eax"""),
]
