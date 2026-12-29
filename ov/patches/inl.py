# SPDX-License-Identifier: BSD-2-Clause
# Ablation "inl": the shadow-stack push and the return check inline at every site instead of calls to the shared
# __bincfi_ss_push and __bincfi_ret: the same loads, compares and stores, minus two call/return pairs per
# call+return (and the push's load of R'-R through its return address). Same security; much larger code.
# A violation at an inline return check is `ud2` (no report) -- enough for a performance measurement.
EDITS = [
    ("rewrite/emit.py",
     """        stub = [f".Lk_{a:x}:", "\\tcall __bincfi_ss_push", SUBQ_RSP_IMM32, f"\\t.long {delta}"]""",
     """        # ABLATION inl: the push inline (SSP first, then R' and R), R' - R a constant
        stub = [f".Lk_{a:x}:", "\\tmov %rax, -8(%rsp)", "\\tmov %rcx, -16(%rsp)", "\\tmov %rdx, -24(%rsp)",
                "\\tmov %gs:0, %rax", "\\tsub $8, %rax", "\\tmov %rax, %gs:0", "\\tmov %gs:8, %rdx",
                "\\tmov (%rsp), %rcx", "\\tmov %rcx, (%rax,%rdx)", f"\\tsub ${delta}, %rcx", "\\tmov %rcx, (%rax)",
                "\\tmov %rcx, (%rsp)", "\\tmov -8(%rsp), %rax", "\\tmov -16(%rsp), %rcx", "\\tmov -24(%rsp), %rdx"]"""),
    ("rewrite/emit.py",
     """        self.out.append(f"\\tcall {kind or '__bincfi_ret'}")
        self.out += self._site(insn)""",
     """        if kind is None:  # ABLATION inl: the check inline
            self.out += ["\\tmov %rax, -8(%rsp)", "\\tmov %rcx, -16(%rsp)", "\\tmov %gs:0, %rax", "\\tmov (%rsp), %rcx",
                         "\\tcmp (%rax), %rcx", "\\tjne .Lbincfi_inl_bad", "\\tmov %gs:8, %rcx", "\\tmov (%rax,%rcx), %rcx",
                         "\\tmov %rcx, (%rsp)", "\\tadd $8, %rax", "\\tmov %rax, %gs:0", "\\tmov -8(%rsp), %rax",
                         "\\tmov -16(%rsp), %rcx"]
        else:
            self.out.append(f"\\tcall {kind}")
            self.out += self._site(insn)"""),
    ("rewrite/emit.py",
     """        out.append(".Lbincfi_bad_direct:\\n\\tud2")""",
     """        out.append(".Lbincfi_bad_direct:\\n\\tud2")
        out.append(".Lbincfi_inl_bad:\\n\\tud2")  # ABLATION inl"""),
]
