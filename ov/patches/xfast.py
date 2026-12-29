# SPDX-License-Identifier: BSD-2-Clause
# Ablation "xfast": a per-module, direct-mapped cache of cross-module translations in front of ld.so's dispatcher.
# A lookup whose target is outside the module (PLT jumps, cross-module indirect calls and jumps) probes 1024 one-word
# entries {low 32 bits of the target | (translation - target) << 32} in two extra pages at the end of the module's
# data segment; a hit skips the dispatcher (register save, module binary search, MTT probe); a miss calls it and
# fills the entry. Upper bound for a "call memo": the cache is writable by the process (a real version must be
# read-only to it, or replace PLT lookups by a translated GOT filled at relocation time). A libffi closure target
# (needs %r10 from the dispatcher) would break on a hit: none in these benchmarks.
EDITS = [
    ("rewrite/rewriter.py",
     """        layout = plan_layout(a, data_pages=1 + ldso.STATE_PAGES)
        rt = ldso.prepare(a, state=layout.data + ldso.PAGE)""",
     """        layout = plan_layout(a, data_pages=3 + ldso.STATE_PAGES)  # ABLATION xfast: +2 pages, the cache
        rt = ldso.prepare(a, state=layout.data + ldso.PAGE)"""),
    ("rewrite/rewriter.py",
     """        layout = plan_layout(a, data_pages=1 + ldso.STATE_PAGES)
        rt = ldso.prepare_static(a, state=layout.data + ldso.PAGE)
    else:
        layout = plan_layout(a)""",
     """        layout = plan_layout(a, data_pages=3 + ldso.STATE_PAGES)
        rt = ldso.prepare_static(a, state=layout.data + ldso.PAGE)
    else:
        layout = plan_layout(a, data_pages=3)  # ABLATION xfast"""),
    ("rewrite/emit.py",
     """            f"\\t.set __bincfi_link_ss, __bincfi_base+{self.layout.data + 80:#x}",""",
     """            f"\\t.set __bincfi_link_ss, __bincfi_base+{self.layout.data + 80:#x}",
            f"\\t.set __bincfi_ftc, __bincfi_base+{self.layout.data + self.layout.data_size - 2 * PAGE:#x}",  # ABLATION xfast"""),
    ("runtime/lookup.s",
     """.macro BINCFI_OTHER slot, bad
	mov	\\slot(%rip), %rcx
	test	%rcx, %rcx
	jz	65f
	lea	-128(%rsp), %rsp
	.cfi_adjust_cfa_offset 128
	call	*%rcx
	lea	128(%rsp), %rsp
	.cfi_adjust_cfa_offset -128
	test	%rax, %rax
	jz	\\bad
	jmp	66f""",
     """.macro BINCFI_OTHER slot, bad
	mov	%eax, %edx			# ABLATION xfast: probe the cache
	shr	$4, %edx
	and	$1023, %edx
	lea	__bincfi_ftc(%rip), %rcx
	mov	(%rcx,%rdx,8), %rdx
	cmp	%eax, %edx
	jne	60f
	sar	$32, %rdx
	add	%rdx, %rax
	jmp	66f
60:	mov	%rax, -40(%rsp)			# the target, for the fill
	mov	\\slot(%rip), %rcx
	test	%rcx, %rcx
	jz	65f
	lea	-128(%rsp), %rsp
	.cfi_adjust_cfa_offset 128
	call	*%rcx
	lea	128(%rsp), %rsp
	.cfi_adjust_cfa_offset -128
	test	%rax, %rax
	jz	\\bad
	mov	%rax, %rdx			# fill, if translation - target fits in 32 bits
	sub	-40(%rsp), %rdx
	movslq	%edx, %rcx
	cmp	%rcx, %rdx
	jne	66f
	shl	$32, %rdx
	mov	-40(%rsp), %ecx
	or	%rcx, %rdx
	mov	%rdx, -48(%rsp)
	shr	$4, %ecx
	and	$1023, %ecx
	lea	__bincfi_ftc(%rip), %rdx
	lea	(%rdx,%rcx,8), %rdx
	mov	-48(%rsp), %rcx
	mov	%rcx, (%rdx)
	jmp	66f"""),
]
