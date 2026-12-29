#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""cnt.py PID... -- read the event counters of every rewritten module mapped in the given processes (the "cnt"
variant: ov/patches/cnt.py). Prints one JSON object: {pid: {module: [slot values]}} on stdout.
The header of a module ("BINCFI\\0\\0" at the start of its code) gives the data segment: u32 at +40 (segment),
u32 at +68 (data_size); the counters are the last two pages of it."""
import json, mmap, os, re, struct, sys

_hdr = {}


def header_vaddr(path):
    """(vaddr of the header, segment, data_size) from the file"""
    if path in _hdr:
        return _hdr[path]
    res = None
    with open(path, "rb") as f:
        data = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        if data[:4] == b"\x7fELF":
            phoff, = struct.unpack_from("<Q", data, 0x20); phentsize, phnum = struct.unpack_from("<HH", data, 0x36)
            at = data.find(b"BINCFI\0\0")
            while at >= 0 and res is None:
                fmt, = struct.unpack_from("<I", data, at + 8)
                if fmt == 9:
                    for i in range(phnum):
                        p_type, p_flags, p_off, p_va, p_pa, p_fsz = struct.unpack_from("<IIQQQQ", data, phoff + i * phentsize)
                        if p_type == 1 and p_off <= at < p_off + p_fsz:
                            seg, = struct.unpack_from("<I", data, at + 40)
                            dsz, = struct.unpack_from("<I", data, at + 68)
                            res = (at - p_off + p_va, seg, dsz)
                            break
                    if res:   # the load bias: the offset-0 mapping starts at the lowest PT_LOAD's page (0 if PIE)
                        lows = [struct.unpack_from("<IIQQ", data, phoff + i * phentsize)[3] for i in range(phnum)
                                if struct.unpack_from("<I", data, phoff + i * phentsize)[0] == 1]
                        res = res + (min(lows) & ~0xfff,)
                at = data.find(b"BINCFI\0\0", at + 8)
    _hdr[path] = res
    return res


def read_pid(pid):
    out = {}
    try:
        maps = open(f"/proc/{pid}/maps").read().splitlines()
        mem = open(f"/proc/{pid}/mem", "rb")
    except OSError:
        return out
    seen = set()
    for l in maps:
        f = l.split()
        if len(f) < 6 or f[2] != "00000000" or not f[5].startswith("/"):
            continue
        path = f[5]
        if path in seen:
            continue
        seen.add(path)
        try:
            h = header_vaddr(path)
        except OSError:
            continue
        if not h:
            continue
        _, seg, dsz, low = h
        base = int(f[0].split("-")[0], 16) - low
        try:
            mem.seek(base + seg + dsz - 2 * 4096)
            vals = struct.unpack("<32Q", mem.read(256))
        except (OSError, ValueError, struct.error):   # gone, or a zombie (reads return nothing)
            continue
        out[os.path.basename(path)] = list(vals)
    return out


if __name__ == "__main__":
    print(json.dumps({p: read_pid(p) for p in sys.argv[1:]}))
