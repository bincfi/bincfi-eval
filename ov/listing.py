#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Label every byte of a rewritten module's binCFI code segment with what it does.

  listing.py bidx                 index build-id -> original file (cache/bidx.json)
  listing.py make DSO...          DSO = a rewritten module (store copy, *.cfi, the loader)

For each DSO: find the original by build-id, rewrite it again with the variant's own bincfi
(Python API, keep_asm) into a scratch file, re-assemble the kept module.s with `as -L` (local
labels kept), check that the assembled .text is byte-identical to the DSO's code segment,
then write cache/<build-id>.json: {code_start, code_size, starts[], buckets[]} -- a run-length
map from offsets in the code segment to buckets (see BUCKETS below).

Run it with the variant's venv python (BCSRC selects the source tree; default v/m5d/src).
Nothing here writes outside ~/bincfi-eval/ov and the scratch dir.
"""
import bisect, json, os, re, subprocess, sys, tempfile
from pathlib import Path

EV = Path.home() / "bincfi-eval"
OV = EV / "ov"
CACHE = Path(os.environ.get("OVCACHE", OV / "cache"))
SCRATCH = Path(os.environ.get("OVTMP", "/tmp/claude-1000/s/979391908548/scratchpad/ov"))

# Runtime routines (lookup.s, pasted into every module) -> bucket
RT = {
    "__bincfi_header": "data",
    "__bincfi_ret": "ret.check", ".Lbincfi_ss_bad": "ret.check",
    "__bincfi_ret_ctx": "retjmp", "__bincfi_ret_jump": "retjmp",
    "__bincfi_ss_push": "call.sspush",
    "__bincfi_plt": "plt.lookup", "__bincfi_icall": "icall.lookup",
    "__bincfi_tail": "jmp.lookup", "__bincfi_jtab": "jmp.lookup", "__bincfi_ij": "jmp.lookup",
    "__bincfi_syscall": "sys", "__bincfi_clone_parent": "sys", "__bincfi_clone_unblock": "sys",
    "__bincfi_clone_child": "sys",
    ".Lbincfi_report": "other", ".Lbincfi_wrong_loader": "other", ".Lbincfi_puts": "other",
    ".Lbincfi_puthex": "other", ".Lbincfi_hex": "data", ".Lbincfi_msg_head": "data",
    ".Lbincfi_bad_direct": "other", ".Lbincfi_ffi_stc": "other", ".Lbincfi_ffi_clc": "other",
    "__bincfi_mtt_ret": "data", "__bincfi_mtt_call": "data", "__bincfi_systab": "data",
    "__bincfi_lptab": "data", "__bincfi_end": "data",
}
# ld.so's runtime (rt.c compiled with gcc -S, rt.s): by name
def rt_bucket(name):
    base = name.split(".")[0] if not name.startswith(".") else name
    if base.startswith("__bincfi_dispatch") or base in ("rt_dispatch", "find_mod", "mtt_lookup", "read_begin",
                                                        "read_end", "ffi_target", "same_bytes", "owner_gone"):
        return "xmod"
    if base.startswith("__bincfi_vdso") or base == "vdso_tramp":
        return "vdso"
    if base in ("__bincfi_sig_tramp", "rt_sig_enter", "rt_sigreturn_fix", "sigaction_hook") or "sig" in base:
        return "signal"
    if base.startswith("__bincfi_ss") or base.startswith("rt_ss") or base.startswith("ss_") or "region" in base:
        return "sshook"
    if base.startswith("__bincfi_sys") or "sys" in base or "clone" in base or "exec" in base or base.startswith("sc"):
        return "sys"
    if base.startswith("__bincfi_ss_"):
        return "sshook"
    return "rt.other"

SITE_RE = re.compile(r"^\.Lo_([0-9a-f]+):")
STUB_RE = re.compile(r"^\.Lk_([0-9a-f]+):")


def readelf_buildid(path):
    out = subprocess.run(["readelf", "-n", str(path)], capture_output=True, text=True).stdout
    m = re.search(r"Build ID: ([0-9a-f]+)", out)
    return m.group(1) if m else None


def cmd_bidx():
    roots = ["/usr/lib/x86_64-linux-gnu", "/usr/bin", "/usr/sbin", "/usr/lib/python3.12", str(EV / "root"),
             str(EV / "work" / "nginx" / "bin-orig"), str(EV / "work" / "py" / "venv")]
    idx = {}
    from elftools.elf.elffile import ELFFile
    for r in roots:
        for dp, dn, fn in os.walk(r, followlinks=False):
            for f in fn:
                p = os.path.join(dp, f)
                if os.path.islink(p) or not os.path.isfile(p):
                    continue
                try:
                    with open(p, "rb") as fh:
                        if fh.read(4) != b"\x7fELF":
                            continue
                        fh.seek(0)
                        e = ELFFile(fh)
                        for sec in e.iter_sections():
                            if sec["sh_type"] == "SHT_NOTE":
                                for n in sec.iter_notes():
                                    if n["n_type"] == "NT_GNU_BUILD_ID":
                                        d = n["n_desc"]; idx.setdefault(d.hex() if isinstance(d, bytes) else d, p)
                except Exception:
                    continue
    CACHE.mkdir(parents=True, exist_ok=True)
    (CACHE / "bidx.json").write_text(json.dumps(idx))
    print(f"{len(idx)} build-ids")


def code_bytes(dso, start, size):
    from elftools.elf.elffile import ELFFile
    with open(dso, "rb") as fh:
        e = ELFFile(fh)
        for seg in e.iter_segments():
            if seg["p_type"] == "PT_LOAD" and seg["p_vaddr"] <= start < seg["p_vaddr"] + seg["p_filesz"]:
                fh.seek(seg["p_offset"] + start - seg["p_vaddr"])
                return fh.read(size)
    return None


def kinds_from_source(src):
    """Per original site X: what its translation is (call/ret/plt/jmp/...); per stub: icall or not."""
    site, stub = {}, {}
    cur = None  # ("o", X) or ("k", X)
    with open(src) as fh:
        for line in fh:
            if line.startswith(".L"):
                m = SITE_RE.match(line)
                if m:
                    cur = ("o", int(m.group(1), 16))
                    continue
                m = STUB_RE.match(line)
                if m:
                    cur = ("k", int(m.group(1), 16))
                    stub[cur[1]] = "call"
                    continue
                continue
            if cur is None or not line.startswith("\t"):
                continue
            t, x = cur
            if t == "k":
                if line.startswith("\tcall __bincfi_icall"):
                    stub[x] = "icall" if stub[x] == "call" else "icall.inl"
                elif stub[x] == "call" and line.startswith("\tmov %gs:0, %rax"):
                    stub[x] = "call.inl"  # ablation inl: inline push (stub longer than 13 bytes)
                continue
            if site.get(x) not in (None, "app"):
                continue
            if line.startswith("\tcall .Lk_"):
                site[x] = "call.site"
            elif line.startswith("\tcall __bincfi_ret_ctx") or line.startswith("\tcall __bincfi_ret_jump"):
                site[x] = "retjmp"
            elif line.startswith("\tcall __bincfi_ret") or line.startswith("\tjne .Lbincfi_inl_bad"):
                site[x] = "ret.site"
            elif line.startswith("\tcall __bincfi_plt"):
                site[x] = "plt.site"
            elif line.startswith("\tcall __bincfi_tail") or line.startswith("\tcall __bincfi_jtab") or line.startswith("\tcall __bincfi_ij"):
                site[x] = "jmp.site"
            elif line.startswith("\tcall __bincfi_ss_") or line.startswith("\tcall .Lbincfi_ss"):
                site[x] = "sshook"
            elif line.startswith("\tBINCFI_CLONE") or line.startswith("\tcall __bincfi_sys") or line.startswith("\tcall rt_") \
                    or (line.startswith("\tcall ") and "__bincfi" not in line and ".L" not in line):
                site[x] = "sys"
            elif line.startswith("\tcall __bincfi_icall"):
                site[x] = "icall.stub"
    return site, stub


def build_map(obj, src, is_ldso):
    site, stub = kinds_from_source(src)
    out = subprocess.run(["nm", "-n", "--defined-only", str(obj)], capture_output=True, text=True, check=True).stdout
    labels = []
    for line in out.splitlines():
        parts = line.split(" ", 2)
        if len(parts) != 3:
            continue
        val, typ, name = parts
        if typ.lower() not in ("t",):
            continue
        labels.append((int(val, 16), name))
    labels.sort(key=lambda x: x[0])
    first_o = min((v for v, n in labels if n.startswith(".Lo_")), default=None)
    starts, buckets = [], []

    def put(off, b):
        if buckets and buckets[-1] == b:
            return
        if starts and starts[-1] == off:
            buckets[-1] = b
            if len(buckets) > 1 and buckets[-2] == b:
                starts.pop(); buckets.pop()
            return
        starts.append(off); buckets.append(b)

    in_rt_c = False
    for i, (v, name) in enumerate(labels):
        if name.startswith(".Lo_"):
            x = int(name[4:], 16)
            put(v, site.get(x, "app"))
        elif name.startswith(".Lk_"):
            x = int(name[4:], 16)
            put(v, "call.stub")
            if stub.get(x) == "icall":  # (inline-push stubs: the icall part stays in call.stub)
                put(v + 13, "icall.stub")
        elif name.startswith(".Lr_") or name.startswith(".Ls_") or name.startswith(".Lt_") or name.startswith(".Ln_"):
            continue  # inside a site: keep its bucket (.Lr_ is followed by the next .Lo_ at the same offset)
        elif name.startswith(".Lsysr_") or name.startswith(".Lsysn_"):
            continue
        elif first_o is not None and v >= first_o:
            if name in RT:
                put(v, RT[name])
            continue  # numeric/local labels inside the translation
        elif name in RT:
            put(v, RT[name])
        elif name.startswith("__bincfi_ss_") or name.startswith(".Lbincfi_ss_"):
            put(v, "sshook")
        elif is_ldso and not name.startswith(".L") and v < (first_o or 1 << 62):
            put(v, rt_bucket(name))
        # anything else (macro-local labels, numeric labels): continue the current bucket
    return starts, buckets


def cmd_make(dsos):
    idx = json.loads((CACHE / "bidx.json").read_text())
    from bincfi.rewrite.rewriter import rewrite
    for dso in dsos:
        dso = os.path.realpath(dso)
        bid = readelf_buildid(dso)
        if bid is None:
            print(f"{dso}: no build-id"); continue
        dst = CACHE / f"{bid}.json"
        if dst.exists():
            print(f"{dso}: cached {dst.name}"); continue
        orig = idx.get(bid)
        if orig is None:
            print(f"{dso}: original not found for {bid}"); continue
        work = SCRATCH / bid
        work.mkdir(parents=True, exist_ok=True)
        out = work / "copy"
        res = rewrite(orig, out, keep_asm=work / "asm")
        obj = work / "asm" / "moduleL.o"
        subprocess.run(["as", "--64", "-L", "-o", str(obj), str(work / "asm" / "module.s")], check=True)
        # the assembled .text (from the -L object: same bytes) vs the DSO's code segment
        text = subprocess.run(["objcopy", "-O", "binary", "--only-section=.text", str(obj), "/dev/stdout"],
                              capture_output=True, check=True).stdout
        have = code_bytes(dso, res.code_start, len(text))
        same = have == text
        is_ldso = "ld-linux" in orig or "ld-bincfi" in dso
        starts, buckets = build_map(obj, work / "asm" / "module.s", is_ldso)
        dst.write_text(json.dumps({"dso": dso, "original": orig, "code_start": res.code_start,
                                   "code_size": len(text), "identical": same, "kinds": dict(res.stats.kinds),
                                   "starts": starts, "buckets": buckets}))
        print(f"{dso}: {orig} code {res.code_start:#x}+{len(text):#x} identical={same} runs={len(starts)}")
        subprocess.run(["rm", "-rf", str(work)])


if __name__ == "__main__":
    if sys.argv[1] == "bidx":
        cmd_bidx()
    elif sys.argv[1] == "make":
        cmd_make(sys.argv[2:])
