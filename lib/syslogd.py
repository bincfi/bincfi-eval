#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: collects the loader's syslog messages during one protected run.  Usage: syslogd.py SOCKET OUT
# Since binCFI's LDR-29 (PR #14) the loader keeps its notes off a program's stderr unless that is a terminal and
# sends them to syslog instead; the protected run's environment names this socket in BINCFI_SYSLOG, so the
# notes reach the harness and not the journal. An AF_UNIX datagram socket, as /dev/log is; each message
# "<PRI>binCFI[PID]: TEXT" (NUL-terminated or not) is written to OUT as "binCFI: TEXT", the form the loader
# writes to stderr, which is what lib/cover.sh scans. Loaders older than LDR-29 ignore BINCFI_SYSLOG.
# Stops on SIGTERM, after draining what is queued. The sender of each message (binCFI[PID]) is looked up at once,
# while it still runs, and written once per PID to OUT.procs as "PID COMMAND LINE": which program a note is from.
import os, re, signal, socket, sys

path, out = sys.argv[1], sys.argv[2]
try:
    os.unlink(path)
except FileNotFoundError:
    pass
s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
s.bind(path)
os.chmod(path, 0o666)
f = open(out, "a", buffering=1)
procs = open(out + ".procs", "a", buffering=1)
seen = set()
pat = re.compile(rb"^<\d+>(?:[A-Z][a-z]{2} [ \d]\d \d\d:\d\d:\d\d )?binCFI(?:\[\d+\])?: ?")
stop = False


def term(*_):
    global stop
    stop = True                # only a flag: a settimeout() here, while recv() is blocked, makes CPython retry the
                               # interrupted recv on a non-blocking socket forever (a busy loop on EAGAIN)


signal.signal(signal.SIGTERM, term)
s.settimeout(0.2)              # from the start: each timeout looks at the flag; after SIGTERM, drain until quiet
open(out + ".ready", "w").close()
while True:
    try:
        m = s.recv(65536)
    except socket.timeout:
        if stop:
            break
        continue
    m = m.rstrip(b"\0\n")
    t = pat.sub(b"", m, count=1)
    pm = re.match(rb"^<\d+>(?:[A-Z][a-z]{2} [ \d]\d \d\d:\d\d:\d\d )?binCFI\[(\d+)\]", m)
    if pm and pm.group(1) not in seen:
        seen.add(pm.group(1))
        try:
            cl = open(b"/proc/" + pm.group(1) + b"/cmdline", "rb").read().rstrip(b"\0").replace(b"\0", b" ")[:300]
        except OSError:
            cl = b"(exited)"
        procs.write(pm.group(1).decode() + " " + cl.decode(errors="replace") + "\n")
    f.write("binCFI: " + t.decode(errors="replace") + ("" if t != m else "  [raw syslog]") + "\n")
os.unlink(path)
