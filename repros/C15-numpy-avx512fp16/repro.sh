#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
# C15: numpy >= 1.26/2.x (x86-simd-sort) contains AVX-512 FP16 code (EVEX map 5/6: vmovsh, vmovw,
# vcomish, vaddph ...), selected at run time only on CPUs that have it. capstone 5.0.x, binCFI's decoder,
# cannot decode these instructions; the sweep hits one at a strong anchor (.dynsym/.eh_frame function
# start) and the whole module is rejected. The module is then a store miss and `import numpy` kills
# the process with exit 127 (C13). Every pandas/scipy/scikit-learn service is affected.
source ~/bincfi-eval/repros/common.sh
PY=$W/py/venv/bin/python
SO=$(ls $W/py/venv/lib/python3.12/site-packages/numpy/_core/_multiarray_umath*.so)
hdr "numpy under the original interpreter"; $PY -c 'import numpy as np; print(np.__version__, np.sort(np.array([3,1,2])))'
hdr "rewrite numpy's core module";           $B rewrite --loader $LDR --store $T/s $SO -o $T/m.so 2>&1 | tail -1
hdr "decoder check (capstone used by bincfi)"
"$(dirname "$B")/python" - <<'EOP'
import capstone
md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
for name, h in [("vmovw  (%rsi),%xmm0   AVX512-FP16", "62f57d086e06"), ("vcomish (%rdi),%xmm0  AVX512-FP16", "62f57c082f07"),
                ("vaddph %zmm2,%zmm1,%zmm0 FP16", "62f5744858c2"), ("vaddps %zmm2,%zmm1,%zmm0 AVX512F", "62f1744858c2")]:
    r = list(md.disasm(bytes.fromhex(h), 0)); print(f"  capstone {capstone.__version__}: {name:34s} -> {(r[0].mnemonic+' '+r[0].op_str) if r else 'UNDECODABLE'}")
EOP
echo "  AVX512-FP16 (EVEX map5/6) instructions in the module: $(objdump -d $SO | grep -cE '^\s+[0-9a-f]+:\s+62 f[56] ')"
hdr "import numpy under protection (module not in the store)"; bc_run $PY -c 'import numpy; print("imported")'; echo "exit status $?"
