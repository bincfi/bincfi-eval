# SPDX-License-Identifier: BSD-2-Clause
"""bce cover: a memcached client for cover/memcached.sh (original Python; memcached itself runs protected).

  mc.py text PORT [--tls CAFILE]   requests from stdin, one per line; a line "<data:TEXT>" sends TEXT as a data
                                   block. Each request is followed by the meta no-op "mn"; the reply is read up to
                                   its "MN", so every response is complete whatever the timing.
  mc.py binary PORT                a fixed sequence in the binary protocol; prints opcode, status, value
  mc.py load PORT THREADS N        THREADS clients, N keys each plus a shared counter; prints the final check
"""
import socket, ssl, struct, sys, threading


def connect(port, ca=None):
    s = socket.create_connection(("127.0.0.1", port), timeout=30)
    if ca:
        ctx = ssl.create_default_context(cafile=ca)
        ctx.check_hostname = False
        s = ctx.wrap_socket(s)
    return s


def until(s, buf, marker):
    while marker not in buf:
        d = s.recv(65536)
        if not d:
            raise SystemExit("connection closed")
        buf += d
    i = buf.index(marker)
    return buf[:i], buf[i + len(marker):]


def text(port, ca):
    s = connect(port, ca)
    buf = b""
    req = []
    for line in sys.stdin.read().split("\n"):
        if not line:
            continue
        if line.startswith("<data:") and line.endswith(">"):
            req.append(line[6:-1].encode() + b"\r\n")
            continue
        if req:
            buf = send(s, buf, req)
        req = [line.encode() + b"\r\n"]
    if req:
        send(s, buf, req)
    s.close()


def send(s, buf, req):
    if req[0].startswith(b"lru_crawler metadump"):   # the crawler answers from its own thread, after a no-op's MN
        s.sendall(req[0])
        out, buf = until(s, buf, b"END\r\n")
        out += b"END\r\n"
    else:
        s.sendall(b"".join(req) + b"mn\r\n")
        out, buf = until(s, buf, b"MN\r\n")
    print("> " + req[0].decode().rstrip())
    sys.stdout.write(out.decode(errors="replace").replace("\r\n", "\n"))
    return buf


OPS = {"get": 0, "set": 1, "add": 2, "replace": 3, "delete": 4, "incr": 5, "decr": 6, "noop": 10,
       "version": 11, "append": 14, "prepend": 15, "touch": 28, "gat": 29}


def bpacket(op, key=b"", value=b"", extras=b"", cas=0):
    return struct.pack(">BBHBBHIIQ", 0x80, OPS[op], len(key), len(extras), 0, 0,
                       len(key) + len(extras) + len(value), 0, cas) + extras + key + value


def bread(s, buf):
    while len(buf) < 24:
        buf += s.recv(65536)
    magic, op, kl, el, dt, status, tl, opq, cas = struct.unpack(">BBHBBHIIQ", buf[:24])
    while len(buf) < 24 + tl:
        buf += s.recv(65536)
    body = buf[24:24 + tl]
    return (op, status, body[el + kl:], body[:el]), buf[24 + tl:]


def binary(port):
    s = connect(port)
    buf = b""
    flags_exp = struct.pack(">II", 0xdeadbeef, 0)
    seq = [("set", b"bk", b"v1", flags_exp), ("get", b"bk", b"", b""), ("add", b"bk", b"x", flags_exp),
           ("replace", b"bk", b"v2", flags_exp), ("append", b"bk", b"-tail", b""), ("prepend", b"bk", b"head-", b""),
           ("get", b"bk", b"", b""), ("incr", b"cnt", b"", struct.pack(">QQI", 5, 100, 0)),
           ("incr", b"cnt", b"", struct.pack(">QQI", 5, 100, 0)), ("decr", b"cnt", b"", struct.pack(">QQI", 7, 0, 0)),
           ("touch", b"bk", b"", struct.pack(">I", 1000)), ("gat", b"bk", b"", struct.pack(">I", 0)),
           ("delete", b"bk", b"", b""), ("get", b"bk", b"", b""), ("delete", b"nokey", b"", b""), ("noop", b"", b"", b"")]
    for op, key, value, extras in seq:
        s.sendall(bpacket(op, key, value, extras))
        (rop, status, val, ext), buf = bread(s, buf)
        shown = val.hex() if op in ("incr", "decr") else val.decode(errors="replace")
        print("%-8s %-6s status=%d value=%s%s" % (op, key.decode(), status, shown,
                                                  " flags=%08x" % struct.unpack(">I", ext)[0] if len(ext) == 4 else ""))
    s.sendall(bpacket("version"))
    (rop, status, val, ext), buf = bread(s, buf)
    print("version status=%d" % status, "value=%s" % ("1.6.x" if val.startswith(b"1.6.") else val))
    s.close()


def load(port, threads, n):
    errors = []

    def worker(t):
        s = connect(port)
        buf = b""
        try:
            for i in range(n):
                v = ("t%d-%d-" % (t, i)) * (1 + i % 7)
                s.sendall(b"set k%d_%d 0 0 %d\r\n%s\r\nincr shared 1\r\nmn\r\n" % (t, i, len(v), v.encode()))
                out, buf = until(s, buf, b"MN\r\n")
                if not out.startswith(b"STORED\r\n"):
                    errors.append(out)
        finally:
            s.close()

    s = connect(port)
    s.sendall(b"set shared 0 0 1\r\n0\r\nmn\r\n")
    until(s, b"", b"MN\r\n")
    ts = [threading.Thread(target=worker, args=(t,)) for t in range(threads)]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    buf = b""
    bad = 0
    for t in range(threads):
        keys = b" ".join(b"k%d_%d" % (t, i) for i in range(n))
        s.sendall(b"get " + keys + b"\r\nmn\r\n")
        out, buf = until(s, buf, b"MN\r\n")
        for i in range(n):
            v = (("t%d-%d-" % (t, i)) * (1 + i % 7)).encode()
            if b"\r\n" + v + b"\r\n" not in b"\r\n" + out:
                bad += 1
    s.sendall(b"get shared\r\nmn\r\n")
    out, buf = until(s, buf, b"MN\r\n")
    print("errors on set: %d; keys missing or wrong: %d; shared counter: %s" % (
        len(errors), bad, out.split(b"\r\n")[1].decode()))


if __name__ == "__main__":
    mode, port = sys.argv[1], int(sys.argv[2])
    if mode == "text":
        text(port, sys.argv[4] if len(sys.argv) > 4 and sys.argv[3] == "--tls" else None)
    elif mode == "binary":
        binary(port)
    else:
        load(port, int(sys.argv[3]), int(sys.argv[4]))
