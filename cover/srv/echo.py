# SPDX-License-Identifier: BSD-2-Clause
"""bce cover: named backend servers for the load-balancer scenarios (cover/haproxy.sh). Original Python.

  echo.py http NAME PORT [DOWNFILE]   HTTP/1.1 (keep-alive). Every reply names the server and echoes the request:
                                      "NAME METHOD PATH" plus the X-Forwarded-For, X-Tag and Cookie headers it got.
                                      GET /health answers 503 while DOWNFILE exists, else 200. a path ending in /big answers 20000
                                      lines (for compression); /login sets a cookie. Header X-Server: NAME.
  echo.py tcp NAME PORT               line echo: each line comes back as "NAME: line".
Deterministic: no Date, no Server version, nothing random.
"""
import http.server, os, socketserver, sys

mode, name, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
down = sys.argv[4] if len(sys.argv) > 4 else None


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def version_string(self):
        return "echo"

    def date_time_string(self, timestamp=None):
        return "Thu, 01 Jan 2026 00:00:00 GMT"

    def log_message(self, *a):
        pass

    def reply(self, code, body, ctype="text/plain", extra=()):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("X-Server", name)
        for k, v in extra:
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(b)

    def handle_any(self):
        n = int(self.headers.get("Content-Length") or 0)
        data = self.rfile.read(n).decode(errors="replace") if n else ""
        if self.path == "/health":
            return self.reply(503 if down and os.path.exists(down) else 200, "health\n")
        if self.path.endswith("/big"):
            return self.reply(200, "".join("line %d of a long text body\n" % i for i in range(20000)))
        extra = [("Set-Cookie", "session=%s-1; Path=/" % name)] if self.path == "/login" else []
        hdr = " ".join("%s=%s" % (k, self.headers.get(k)) for k in ("X-Forwarded-For", "X-Tag", "Cookie", "X-Real") if self.headers.get(k))
        self.reply(200, "%s %s %s%s%s\n" % (name, self.command, self.path, (" " + hdr) if hdr else "", (" body=" + data) if data else ""), extra=extra)

    do_GET = do_POST = do_HEAD = do_PUT = do_DELETE = handle_any


class TS(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


class T(socketserver.StreamRequestHandler):
    def handle(self):
        for line in self.rfile:
            self.wfile.write(("%s: %s" % (name, line.decode(errors="replace"))).encode())


TS(("127.0.0.1", port), H if mode == "http" else T).serve_forever()
