#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# lib/triage.py -- explains the violations and crashes of a variant's coverage scenarios, without a person.
#   python3 -I lib/triage.py RUNS_COVER_DIR BINCFI_CLI STORE [app/scenario...]
# For every scenario whose latest verdict is VIOLATION or CRASH (or the ones named), it reads the triage run that
# lib/cover.sh made (runs/<v>/cover/<app>/<scenario>/triage/: the protected run again, with LD_DEBUG=files, so
# module bases are known) and writes, next to it, triage.md and triage.json:
#   - each violation: kind, the module and offset of the site and of the target (original file offsets: binCFI
#     reports original addresses), the function they are in, how the variant labelled the site (bincfi sites),
#     the original code before the site and at the target;
#   - a likely cause: a signature from expected/signatures.tsv (a site already in the catalog), else a rule on the
#     code's shape (a retpoline thunk, an unrecognized jump table, a target in the middle of a function, ...);
#   - for a crash: the kernel's log lines (segfault at ... ip ... in <file>), the ip mapped the same way.
# Writes cover/triage.json (all scenarios) too. Reads only; runs objdump, nm and the variant's `bincfi sites`.
import json, os, re, subprocess, sys, fnmatch, glob

COVER, BCLI, STORE = sys.argv[1], sys.argv[2], sys.argv[3]
ONLY = sys.argv[4:]
EV = os.path.expanduser("~/bincfi-eval")
VIOL = re.compile(r"CFI violation: (.+?) at (0x[0-9a-f]+) to (0x[0-9a-f]+)")
CALLER_SAVED = {"rax", "rcx", "rdx", "rsi", "rdi", "r8", "r9", "r10", "r11"}


def run(cmd, timeout=60):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                              env=dict(os.environ, LC_ALL="C")).stdout
    except Exception:
        return ""


def ldconfig_map():
    m = {}
    for line in run(["/sbin/ldconfig", "-p"]).splitlines():
        x = re.match(r"\s+(\S+) \(libc6,x86-64[^)]*\) => (\S+)", line)
        if x and x.group(1) not in m:
            m[x.group(1)] = x.group(2)
    return m


LDC = None


def modules(tdir):
    """LD_DEBUG=files output of every process of the run -> [(pid, path, base, size)]"""
    global LDC
    mods = []
    for f in sorted(glob.glob(os.path.join(tdir, "*.[0-9]*"))):
        pid = f.rsplit(".", 1)[1]
        name, inits = None, {}
        lines = open(f, errors="replace").read().splitlines()
        pend = []
        for line in lines:
            x = re.search(r"file=(\S+) \[\d+\];\s+generating link map", line)
            if x:
                name = x.group(1)
                continue
            x = re.search(r"base: 0x([0-9a-f]+)\s+size: 0x([0-9a-f]+)", line)
            if x and name:
                pend.append((name, int(x.group(1), 16), int(x.group(2), 16)))
                name = None
                continue
            x = re.search(r"calling init: (\S+)", line)
            if x:
                inits[os.path.basename(x.group(1))] = x.group(1)
        for name, base, size in pend:
            path = name if "/" in name else inits.get(name)
            if not path:
                if LDC is None:
                    LDC = ldconfig_map()
                path = LDC.get(name, name)
            mods.append((pid, path, base, size))
    return mods


def locate(mods, addr):
    hits = {(p, b) for _, p, b, s in mods if b <= addr < b + s}
    if not hits:
        return None
    path, base = sorted(hits)[0]
    return path, addr - base, len(hits) > 1


SYMS = {}


def symbols(path):
    if path in SYMS:
        return SYMS[path]
    out = {}
    for args in (["nm", "-D", "--defined-only"], ["nm", "--defined-only"]):
        for line in run(args + [path]).splitlines():
            x = re.match(r"([0-9a-f]+) ([TtWwiI]) (\S+)", line)
            if x:
                out.setdefault(int(x.group(1), 16), x.group(3).split("@")[0])
    SYMS[path] = sorted(out.items())
    return SYMS[path]


def symbol_at(path, off):
    best = None
    for a, n in symbols(path):
        if a <= off:
            best = (a, n)
        else:
            break
    return best   # (start, name) or None (stripped: no symbol below)


def disasm(path, start, stop):
    out = run(["objdump", "-d", "--no-show-raw-insn", "--start-address=%#x" % start, "--stop-address=%#x" % stop, path])
    ins = []
    for line in out.splitlines():
        x = re.match(r"\s*([0-9a-f]+):\s+(.*)$", line)
        if x and x.group(2).strip() and not x.group(2).startswith("..."):
            ins.append((int(x.group(1), 16), re.sub(r"\s+", " ", x.group(2).strip())))
    return ins


def code_before(path, off):
    """the instructions from the function start (or up to 0x100 bytes back, if no symbol is near) to the site"""
    s = symbol_at(path, off)
    starts = ([s[0]] if s and off - s[0] < 0x2000 else []) + [max(0, off - d) for d in (0x100, 0xa0, 0x60, 0x30)]
    for start in starts:
        ins = [i for i in disasm(path, start, off + 16) if i[0] <= off]
        if any(a == off for a, _ in ins):   # decoding from here reached the site: in step with the code
            return ins
    return ins


def code_at(path, off, n=4):
    return disasm(path, off, off + 32)[:n]


def store_copy(path):
    out = run([BCLI, "store", "path", "--store", STORE, path])
    x = re.match(r".*: (\S+)\s*$", out.strip().splitlines()[-1]) if out.strip() else None
    return x.group(1) if x else None


def site_label(copy, off):
    if not copy:
        return None
    lines = [l.strip() for l in run([BCLI, "sites", copy, "--site", "%#x" % off]).splitlines() if l.strip()]
    return lines[-1] if len(lines) > 1 else None


def signatures():
    sig = []
    f = os.path.join(EV, "expected", "signatures.tsv")
    if os.path.exists(f):
        for line in open(f):
            if line.startswith("#") or not line.strip():
                continue
            p = line.rstrip("\n").split("\t")
            if len(p) >= 5:
                sig.append(p)
    return sig


SIGS = signatures()


def classify(kind, v):
    """-> (case id or '', likely cause). v: the facts gathered for one violation."""
    mod = os.path.basename(v.get("module") or "")
    for glob_, kre, off, case, text in SIGS:
        if fnmatch.fnmatch(mod, glob_) and re.search(kre, kind) and (off == "*" or v.get("site_off") == int(off, 16)):
            return case, text + " (expected/signatures.tsv)"
    before = [t for _, t in v.get("window", [])]
    site = before[-1] if before and v["window"][-1][0] == v.get("site_off") else ""
    prev = before[-2] if len(before) > 1 else ""
    if kind.startswith("ret (return address changed"):
        if re.match(r"ret", site) and re.match(r"mov %r\w+,\(%rsp\)", prev):
            return "C25?", ("retpoline thunk: `%s; ret` jumps by overwriting its own return address (clang "
                            "-mretpoline / GCC -mindirect-branch=thunk / lld -z retpolineplt); binCFI has no special "
                            "case for it yet (issue #20, repros/C25)" % prev)
        if re.match(r"ret", site) and re.match(r"lea 0x8\(%rsp\),%rsp", prev):
            return "C25?", "return thunk (GCC -mfunction-return=thunk): `lea 8(%rsp),%rsp; ret` (issue #20, repros/C25)"
        return "", ("a return to an address other than the one its call pushed: a stack switch the shadow stack "
                    "does not follow (coroutines, fibers, green threads: C22), longjmp-like unwinding, a signal "
                    "frame (C18), or code that edits its return address. Look at the function: " + str(v.get("site_func")))
    if kind == "ret (a jump: push; ret)":
        return "", "`push X; ret` used as a jump; the pushed value is not a return address"
    same_func = v.get("target_module") == v.get("module") and v.get("site_func") and v.get("site_func") == v.get("target_func")
    if kind in ("ijmp", "jump table", "tail call") and re.search(r"jmp \*%r\w+", site):
        if same_func or (v.get("target_module") == v.get("module") and abs(v.get("target_off", 0) - v.get("site_off", 0)) < 0x4000
                         and not v.get("target_is_func")):
            why = "unrecognized jump table: an indirect jump to a case label in the same function"
            # the base register: `movslq (%rB,%rI,4),%rX; add %rB,%rX` before the jump; kept in a caller-saved
            # register across a call between its lea and the jump: GCC -fipa-ra (C24)
            base = None
            for t in reversed(before[:-1]):
                x = re.match(r"add %(r\w+),%r\w+", t)
                if x:
                    base = x.group(1)
                    break
            if base:
                lea = [i for i, t in enumerate(before) if re.search(r"lea .*\(%rip\),%" + base + r"\b", t)]
                calls = [t for i, t in enumerate(before) if t.startswith("call") and lea and i > lea[-1]]
                if base in CALLER_SAVED and calls:
                    return "C24?", why + ("; its base %%%s (caller-saved) is kept across `%s`: GCC -fipa-ra, the walk "
                                          "assumes the call clobbers it (issue #19, repros/C24)" % (base, calls[-1]))
                if base in CALLER_SAVED and not lea:
                    return "C24?", why + ("; base %%%s (caller-saved) set before the code shown: maybe kept across a "
                                          "call (GCC -fipa-ra, issue #19); run `bincfi analyze` on the module" % base)
            return "", why + "; `bincfi analyze` on the module shows why the walk gave up"
    if kind in ("icall", "plt", "tail call", "ijmp"):
        if v.get("target_module") is None:
            return "", "the target is in no module LD_DEBUG listed: JIT code, the vDSO, the loader itself, or a corrupted pointer"
        if v.get("target_is_func"):
            return "", ("the target starts a function (%s) that the analysis did not put in the CALL table: an address "
                        "taken in a way the analysis misses (computed, in data it does not scan)" % v.get("target_func"))
        return "", ("the target is in the middle of %s: a computed code pointer, a target the analysis misses, or "
                    "a real control-flow hijack" % (v.get("target_func") or "a function"))
    return "", ""


def triage_violation(mods, kind, site, tgt):
    v = {"kind": kind, "site": site, "target": tgt}
    loc = locate(mods, int(site, 16))
    if loc:
        v["module"], v["site_off"], amb = loc
        if amb:
            v["ambiguous"] = True
        s = symbol_at(v["module"], v["site_off"])
        v["site_func"] = s[1] if s else None
        v["site_sym"] = "%s+%#x" % (s[1], v["site_off"] - s[0]) if s else None
        v["window"] = code_before(v["module"], v["site_off"])
        v["code_before"] = v["window"][-14:]
        v["copy"] = store_copy(v["module"])
        v["label"] = site_label(v["copy"], v["site_off"])
    tl = locate(mods, int(tgt, 16))
    v["target_module"] = None
    if tl:
        v["target_module"], v["target_off"], _ = tl
        s = symbol_at(tl[0], tl[1])
        v["target_func"] = s[1] if s else None
        v["target_sym"] = "%s+%#x" % (s[1], tl[1] - s[0]) if s else None
        v["target_is_func"] = bool(s and s[0] == tl[1])
        v["code_target"] = code_at(tl[0], tl[1])
    v["case"], v["cause"] = classify(kind, v)
    return v


def crash_lines(tdir, mods):
    out = []
    f = os.path.join(tdir, "dmesg")
    if not os.path.exists(f):
        return out
    for line in open(f, errors="replace"):
        line = line.strip()
        c = {"line": line}
        x = re.search(r" ip ([0-9a-f]+)", line)
        if x:
            loc = locate(mods, int(x.group(1), 16))
            if loc:
                c["module"], c["off"], _ = loc
                s = symbol_at(loc[0], loc[1])
                c["func"] = "%s+%#x" % (s[1], loc[1] - s[0]) if s else None
            else:
                c["note"] = "ip outside the original code of every module: in translated code, a stub, or the loader"
        out.append(c)
    return out


def hx(v):
    return "%#x" % v if isinstance(v, int) else str(v)


def markdown(app_scn, verdict, res):
    md = ["### %s (%s)" % (app_scn, verdict), ""]
    if not res["triaged"]:
        md += ["No triage run recorded (the scenario ran before triage existed, or under CV_NOTRIAGE). Re-run it: "
               "`./bce triage <v> %s --rerun`." % app_scn, ""]
    for v in res["violations"]:
        md.append("- **%s** at `%s` to `%s`" % (v["kind"], v["site"], v["target"]))
        if v.get("module"):
            md.append("  - site: `%s` + `%s`%s%s" % (v["module"], hx(v["site_off"]), " (%s)" % v["site_sym"] if v.get("site_sym") else "",
                                                     " (ambiguous: several processes)" if v.get("ambiguous") else ""))
            if v["kind"].startswith("ret"):
                md.append("  - a return: the shadow stack checks it (no `bincfi sites` record)")
            else:
                md.append("  - binCFI's label: `%s`" % (v.get("label") or "(no record in bincfi sites)"))
        else:
            md.append("  - site: in no module listed by LD_DEBUG (the loader itself, or code outside any file)")
        if v.get("target_module"):
            md.append("  - target: `%s` + `%s`%s%s" % (v["target_module"], hx(v["target_off"]),
                                                       " (%s)" % v["target_sym"] if v.get("target_sym") else "",
                                                       ", a function start" if v.get("target_is_func") else ""))
        else:
            md.append("  - target: in no module")
        if v.get("cause"):
            md.append("  - **likely cause%s:** %s" % (" [%s]" % v["case"] if v.get("case") else "", v["cause"]))
        if v.get("code_before"):
            md += ["", "    ```", "    # before the site (original code)"] + ["    %6x: %s" % (a, t) for a, t in v["code_before"]]
            if v.get("code_target"):
                md += ["    # at the target"] + ["    %6x: %s" % (a, t) for a, t in v["code_target"]]
            md += ["    ```", ""]
    for c in res["crashes"]:
        md.append("- kernel: `%s`" % c["line"][:220])
        if c.get("module"):
            md.append("  - ip: `%s` + `%s`%s" % (c["module"], hx(c["off"]), " (%s)" % c["func"] if c.get("func") else ""))
        elif c.get("note"):
            md.append("  - " + c["note"])
    for l in res["other_lines"][:8]:
        md.append("- binCFI said: `%s`" % l[:200])
    if res["triaged"] and not res["violations"] and not res["crashes"]:
        md.append("- the triage run showed no violation and no kernel message (it did not fail the same way: timing?)")
    md.append("")
    return "\n".join(md)


def main():
    latest = os.path.join(COVER, "latest.tsv")
    verdicts = {}
    if os.path.exists(latest):
        for line in open(latest):
            p = line.rstrip("\n").split("\t")
            if len(p) > 2:
                verdicts[p[1]] = p[2]
    todo = ONLY or sorted(k for k, s in verdicts.items() if s in ("VIOLATION", "CRASH"))
    allres = {}
    for k in todo:
        R = os.path.join(COVER, k)
        tdir = os.path.join(R, "triage")
        triaged = os.path.isdir(tdir)
        src = os.path.join(tdir if triaged else R, "binCFI-lines")
        lines = [re.sub(r"^\s*\d+\s+", "", l.rstrip("\n")) for l in open(src, errors="replace")] if os.path.exists(src) else []
        mods = modules(tdir) if triaged else []
        res = {"verdict": verdicts.get(k, "?"), "triaged": triaged, "violations": [], "crashes": [], "other_lines": []}
        seen = set()
        for l in lines:
            x = VIOL.search(l)
            if x:
                v = triage_violation(mods, *x.groups()) if mods else {"kind": x.group(1), "site": x.group(2), "target": x.group(3)}
                key = (v["kind"], v.get("module"), v.get("site_off", v["site"]))
                if key in seen:
                    continue
                seen.add(key)
                if not mods:
                    v["case"], v["cause"] = "", ""
                res["violations"].append(v)
            elif l.startswith("binCFI: "):
                res["other_lines"].append(l)
        res["crashes"] = crash_lines(tdir, mods) if triaged else []
        res["markdown"] = markdown(k, res["verdict"], res)
        for v in res["violations"]:
            v.pop("window", None)
        allres[k] = res
        os.makedirs(R, exist_ok=True)
        with open(os.path.join(R, "triage.md"), "w") as f:
            f.write(res["markdown"])
        with open(os.path.join(R, "triage.json"), "w") as f:
            json.dump(res, f, indent=1)
    # cover/triage.json: a full pass replaces it; named scenarios update their entries
    tj = os.path.join(COVER, "triage.json")
    old = json.load(open(tj)) if ONLY and os.path.exists(tj) else {}
    old.update(allres)
    with open(tj, "w") as f:
        json.dump(old, f, indent=1)
    for k, r in allres.items():
        causes = sorted({(v.get("case") or "?") for v in r["violations"]}) or (["crash"] if r["crashes"] else ["-"])
        print("  %-9s %-34s %s" % (r["verdict"], k, ", ".join(causes)))


main()
