#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""classify.py [--json OUT] [--need] DATA...  -- bucket the samples of perf.data files (ov/bench.sh ... perf)

Each sample (user-space cpu-clock IP) is mapped to its module and module-relative address; in a rewritten module
whose listing is in ov/cache (listing.py make), to the bucket of that byte:
  app            translated original instructions (the program's own work)
  call.site      `call .Lk_S` that replaces a call          call.stub   the stub: call ss_push; subq; jmp f'
  call.sspush    __bincfi_ss_push (shadow-stack push)
  icall.stub     an indirect call's stub after the push    icall.lookup __bincfi_icall (CALL-table probe)
  ret.site       `call __bincfi_ret; nopl; ret`            ret.check   __bincfi_ret (shadow-stack pop + compare)
  plt.site       `pushq; call __bincfi_plt; nopl; lea; jmp*`  plt.lookup __bincfi_plt
  jmp.site       `lea; pushq; call __bincfi_X; nopl`        jmp.lookup  __bincfi_tail/jtab/ij (ends in ret $128)
  retjmp         __bincfi_ret_jump/_ctx (push;ret as a jump)  sshook M5d hooks (setjmp/longjmp/contexts/eh)
  xmod           ld.so's cross-module dispatcher (rt_dispatch: module binary search + MTT probe)
  sys            hooked system calls (stub, rt_syscall)     vdso  vDSO trampolines   signal  signal trampoline
  rt.other       other loader-runtime code                   other  binCFI misc
Unrewritten modules (the original binaries, the vDSO) count as app/native.
--need: only list the rewritten modules with samples but no listing yet.
"""
import bisect, collections, json, os, re, subprocess, sys
from pathlib import Path

OV = Path.home() / "bincfi-eval" / "ov"
CACHE = Path(os.environ.get("OVCACHE", OV / "cache"))
PERF = str(Path.home() / "bincfi-eval" / "tools" / "perf")
LINE = re.compile(r"^\s*(\d+)\s+([0-9a-f]+)\s+\((.*)\+0x([0-9a-f]+)\)\s*$")

_bid, _loads, _maps = {}, {}, {}


def build_id(path):
    if path not in _bid:
        out = subprocess.run(["readelf", "-n", path], capture_output=True, text=True).stdout
        m = re.search(r"Build ID: ([0-9a-f]+)", out)
        _bid[path] = m.group(1) if m else None
    return _bid[path]


def loads(path):
    """[(p_offset, p_vaddr, p_filesz)] of the PT_LOADs"""
    if path not in _loads:
        out = subprocess.run(["readelf", "-lW", path], capture_output=True, text=True).stdout
        segs = []
        for l in out.splitlines():
            f = l.split()
            if f and f[0] == "LOAD":
                segs.append((int(f[1], 16), int(f[2], 16), int(f[4], 16)))
        _loads[path] = segs
    return _loads[path]


def listing(path):
    if path not in _maps:
        b = build_id(path)
        f = CACHE / f"{b}.json" if b else None
        if f and f.exists():
            d = json.loads(f.read_text())
            _maps[path] = (d["code_start"], d["code_size"], d["starts"], d["buckets"])
        else:
            _maps[path] = None
    return _maps[path]


def rewritten(path):
    """A binCFI copy: has a .bincfi.map section"""
    key = ("rw", path)
    if key not in _bid:
        out = subprocess.run(["readelf", "-SW", path], capture_output=True, text=True).stdout
        _bid[key] = ".bincfi.map" in out
    return _bid[key]


def short(path):
    p = os.path.basename(path)
    if "/store/" in path:
        b = listing(path)
        try:
            d = json.loads((CACHE / f"{build_id(path)}.json").read_text())
            p = os.path.basename(d["original"]) + "*"
        except Exception:
            p = "store:" + p[:8]
    return p


def classify(data):
    out = subprocess.run([PERF, "script", "-i", data, "-F", "pid,ip,dso,dsoff"], capture_output=True, text=True).stdout
    by_b, by_db, need, n = collections.Counter(), collections.Counter(), collections.Counter(), 0
    for line in out.splitlines():
        m = LINE.match(line)
        n += 1
        if not m:
            by_b["unknown"] += 1; by_db[("?", "unknown")] += 1
            continue
        pid, ip, dso, off = m.group(1), m.group(2), m.group(3), int(m.group(4), 16)
        if dso.startswith("["):
            b = "vdso" if "vdso" in dso else "unknown"
            by_b[b] += 1; by_db[(dso, b)] += 1
            continue
        if not os.path.exists(dso) or not rewritten(dso):
            by_b["app"] += 1; by_db[(dso, "app")] += 1
            continue
        lm = listing(dso)
        if lm is None:
            need[dso] += 1; by_b["unlabelled"] += 1; by_db[(dso, "unlabelled")] += 1
            continue
        va = None
        for po, pv, fs in loads(dso):
            if po <= off < po + fs:
                va = off - po + pv
                break
        cs, csz, starts, buckets = lm
        if va is None or not (cs <= va < cs + csz):
            b = "outside"
        else:
            b = buckets[bisect.bisect_right(starts, va - cs) - 1]
        by_b[b] += 1; by_db[(dso, b)] += 1
    return n, by_b, by_db, need


ORDER = ["app", "call.site", "call.stub", "call.sspush", "ret.site", "ret.check", "icall.stub", "icall.lookup",
         "plt.site", "plt.lookup", "xmod", "jmp.site", "jmp.lookup", "retjmp", "sshook", "sys", "vdso", "signal",
         "rt.other", "other", "outside", "unlabelled", "unknown", "data"]
GROUP = {"app": "app", "call.site": "call", "call.stub": "call", "call.sspush": "call", "ret.site": "ret",
         "ret.check": "ret", "icall.stub": "icall", "icall.lookup": "icall", "plt.site": "plt", "plt.lookup": "plt",
         "xmod": "xmod", "jmp.site": "jmp", "jmp.lookup": "jmp", "retjmp": "jmp", "sshook": "other", "sys": "sys",
         "vdso": "other", "signal": "other", "rt.other": "other", "other": "other", "outside": "other",
         "unlabelled": "unlabelled", "unknown": "other", "data": "other"}


def main():
    args = sys.argv[1:]
    js, need_only = None, False
    if args and args[0] == "--json":
        js = args[1]; args = args[2:]
    if args and args[0] == "--need":
        need_only = True; args = args[1:]
    allres, needs = {}, collections.Counter()
    for data in args:
        n, by_b, by_db, need = classify(data)
        needs.update(need)
        allres[os.path.basename(data).replace(".data", "")] = {
            "samples": n, "buckets": dict(by_b),
            "by_dso": {f"{short(d)}|{b}": c for (d, b), c in by_db.items()}}
        if need_only:
            continue
        print(f"== {data}: {n} samples")
        for b in ORDER:
            if by_b.get(b):
                print(f"  {b:13s} {by_b[b]:7d} {100 * by_b[b] / n:6.1f}%")
        top = sorted(by_db.items(), key=lambda kv: -kv[1])[:12]
        print("  top (module, bucket): " + "; ".join(f"{short(d)} {b} {100 * c / n:.1f}%" for (d, b), c in top))
    if needs:
        print("NEED " + " ".join(d for d, _ in needs.most_common()))
    if js:
        Path(js).write_text(json.dumps(allres, indent=1))


if __name__ == "__main__":
    main()
