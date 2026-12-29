#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: a client of GIMP's Script-Fu server (plug-in-script-fu-server), for the gimp GUI scenario: sends each
# argument as one Script-Fu command and prints the server's answer.  Usage: sfclient.py PORT COMMAND...
# Protocol (GIMP's script-fu-server.c): request 'G', length (2 bytes, big-endian), text; reply 'G', error flag
# (1 byte, 0 = success), length (2 bytes), text.  Exit status 1 if any command failed.
import socket, struct, sys

port, cmds = int(sys.argv[1]), sys.argv[2:]
s = socket.create_connection(("127.0.0.1", port), timeout=300)
f = s.makefile("rb")
bad = 0
for c in cmds:
    b = c.encode()
    s.sendall(b"G" + struct.pack(">H", len(b)) + b)
    h = f.read(4)
    if len(h) < 4 or h[:1] != b"G":
        print("sfclient: bad reply header %r" % h)
        sys.exit(2)
    err, n = h[1], struct.unpack(">H", h[2:4])[0]
    text = f.read(n).decode(errors="replace")
    print("%s %s" % ("ERROR" if err else "ok", text))
    bad |= bool(err)
sys.exit(1 if bad else 0)
