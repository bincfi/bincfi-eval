#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: the test HTTP/HTTPS server shared by the client scenarios (lynx, curl, wget, git, ...).
# Deterministic: fixed Date/Server headers, generated bodies, no randomness, so the original and the protected
# client see the same bytes.  Usage: httpd.py HTTP_PORT HTTPS_PORT CERT KEY
import base64, gzip, hashlib, http.server, json, socketserver, ssl, sys, threading, time, urllib.parse, zlib

DATE = "Thu, 01 Jan 2026 00:00:00 GMT"

PAGE = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>bce cover &mdash; main page</title>
<link rel="next" href="/crawl/a.html"><meta name="description" content="test page"></head>
<body>
<h1>Main heading &amp; entities: &lt;&gt; &copy; &eacute;t&eacute; &#x263A; &#8364;</h1>
<p>Paragraph with <b>bold</b>, <i>italic</i>, <code>code</code>, <a href="/page2.html">a link</a>,
<a href="/redirect?n=2">a redirect</a>, <a href="#frag">a fragment</a>, and <a href="mailto:x@example.invalid">mail</a>.</p>
<h2 id="frag">Lists</h2>
<ul><li>one<ul><li>one.a</li><li>one.b<ol><li>deep 1</li><li>deep 2</li></ol></li></ul></li><li>two</li></ul>
<dl><dt>term</dt><dd>definition text that is long enough to wrap around the default width of the dump output
in lynx and similar text browsers, so that the formatter has to break lines.</dd></dl>
<h2>Table</h2>
<table border="1"><caption>A table</caption><tr><th>Name</th><th>Value</th><th>Note</th></tr>
<tr><td>alpha</td><td align="right">1</td><td rowspan="2">spans two rows</td></tr>
<tr><td>beta</td><td align="right">22</td></tr><tr><td colspan="2">colspan two</td><td>x</td></tr></table>
<h2>Forms</h2>
<form action="/echo" method="post"><input type="text" name="q" value="query text">
<input type="password" name="pw" value="secret"><input type="checkbox" name="c1" checked> check
<input type="radio" name="r" value="a" checked> a <input type="radio" name="r" value="b"> b
<select name="s"><option>first</option><option selected>second</option><option>third</option></select>
<textarea name="t" rows="3" cols="30">multi
line</textarea><input type="hidden" name="h" value="hidden"><input type="submit" value="Send"></form>
<form action="/echo" method="get"><input name="g" value="getval"><input type="submit"></form>
<pre>preformatted   text
    keeps   spacing</pre>
<blockquote>A quotation.</blockquote>
<p>Image: <img src="/img.png" alt="[an image]"> and <img src="/noalt.png">.</p>
<p>Unicode: &#x4e2d;&#x6587; &#x0410;&#x0411;&#x0412; &#x03b1;&#x03b2;&#x03b3; &#x05d0;&#x05d1; &#x1F600;</p>
<p><a href="/cookie/set">set cookies</a> <a href="/cookie/show">show cookies</a> <a href="/auth/basic">auth</a>
<a href="/gzip">gzip</a> <a href="/latin1.html">latin1</a> <a href="/sjis.html">sjis</a> <a href="/big">big</a></p>
</body></html>
"""

def body_bytes(n, seed=b"bce"):
    out, i = bytearray(), 0
    while len(out) < n:
        out += hashlib.sha256(seed + str(i).encode()).digest(); i += 1
    return bytes(out[:n])

BIG = body_bytes(3 * 1024 * 1024)
TEXTBIG = "".join(f"line {i:06d} {hashlib.md5(str(i).encode()).hexdigest()}\n" for i in range(60000)).encode()

def crawl_page(name):
    links = {"a": "bcd", "b": "ce", "c": "a", "d": "e", "e": ""}[name]
    items = "".join(f'<li><a href="/crawl/{l}.html">page {l}</a></li>' for l in links)
    return f"<html><head><title>crawl {name}</title></head><body><h1>Crawl page {name}</h1><ul>{items}</ul><p>Text of {name}.</p></body></html>"

class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "bce-httpd/1"
    sys_version = ""

    def date_time_string(self, timestamp=None): return DATE
    def version_string(self): return "bce-httpd/1"
    def log_message(self, *a): pass

    def send(self, code, body, ctype="text/html; charset=utf-8", headers=()):
        if isinstance(body, str): body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        for k, v in headers: self.send_header(k, v)
        if self.command == "HEAD":
            self.send_header("Content-Length", str(len(body))); self.end_headers(); return
        self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def read_body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            data = b""
            while True:
                size = int(self.rfile.readline().strip() or b"0", 16)
                if size == 0: self.rfile.readline(); break
                data += self.rfile.read(size); self.rfile.readline()
            return data
        return self.rfile.read(n) if n else b""

    def echo(self, body=b""):
        u = urllib.parse.urlsplit(self.path)
        keep = ("content-type", "content-length", "cookie", "authorization", "range", "x-test", "accept-encoding",
                "if-none-match", "if-modified-since", "referer", "transfer-encoding", "expect", "accept-language", "user-agent")
        hdrs = sorted((k.lower(), v) for k, v in self.headers.items() if k.lower() in keep)
        r = {"method": self.command, "path": u.path, "query": urllib.parse.parse_qs(u.query, keep_blank_values=True),
             "headers": hdrs, "body_len": len(body), "body_sha256": hashlib.sha256(body).hexdigest()}
        ct = self.headers.get("Content-Type", "")
        if ct.startswith("application/x-www-form-urlencoded"):
            r["form"] = urllib.parse.parse_qs(body.decode("latin1"), keep_blank_values=True)
        elif ct.startswith("multipart/form-data"):
            b = ct.split("boundary=")[1].strip('"').encode()
            parts = [p for p in body.split(b"--" + b) if p.strip() not in (b"", b"--")]
            r["parts"] = [{"headers": p.split(b"\r\n\r\n", 1)[0].decode("latin1").strip().splitlines(),
                           "sha256": hashlib.sha256(p.split(b"\r\n\r\n", 1)[1][:-2]).hexdigest()} for p in parts]
        elif body and len(body) < 4096:
            r["text"] = body.decode("latin1")
        self.send(200, json.dumps(r, indent=1, sort_keys=True) + "\n", "application/json")

    def do_HEAD(self): self.do_GET()
    def do_PUT(self): self.echo(self.read_body())
    def do_DELETE(self): self.echo()
    def do_POST(self):
        body = self.read_body()
        if self.path.startswith("/redirect-post"):
            return self.send(303, "", headers=[("Location", "/echo?after=post")])
        self.echo(body)

    def do_GET(self):
        u = urllib.parse.urlsplit(self.path); q = urllib.parse.parse_qs(u.query); p = u.path
        if p in ("/", "/index.html", "/page.html"): return self.send(200, PAGE)
        if p == "/page2.html":
            return self.send(200, "<html><head><title>page 2</title></head><body><h1>Second page</h1><p><a href='/'>back</a></p></body></html>")
        if p == "/latin1.html":
            return self.send(200, "<html><body><p>Latin-1: caf\xe9 na\xefve \xa9 \xbd \xfc\xf6\xe4\xdf</p></body></html>".encode("latin1"),
                             "text/html; charset=iso-8859-1")
        if p == "/sjis.html":
            return self.send(200, "<html><body><p>Shift_JIS: \u65e5\u672c\u8a9e\u306e\u30c6\u30ad\u30b9\u30c8</p></body></html>".encode("shift_jis"),
                             "text/html; charset=shift_jis")
        if p == "/koi8.html":
            return self.send(200, "<html><body><p>KOI8-R: \u041f\u0440\u0438\u0432\u0435\u0442, \u043c\u0438\u0440</p></body></html>".encode("koi8_r"),
                             "text/html; charset=koi8-r")
        if p == "/plain.txt": return self.send(200, "plain text\nline 2\n\ttabbed\n", "text/plain; charset=utf-8")
        if p == "/json": return self.send(200, json.dumps({"a": [1, 2, 3], "b": {"c": "d"}, "u": "\u00e9\u4e2d"}), "application/json")
        if p == "/redirect":
            n = int(q.get("n", ["1"])[0])
            return self.send(302, "", headers=[("Location", f"/redirect?n={n-1}" if n > 1 else "/page2.html")])
        if p == "/redirect301": return self.send(301, "", headers=[("Location", "/page2.html")])
        if p == "/redirect-abs": return self.send(302, "", headers=[("Location", f"http://127.0.0.1:{self.server.server_address[1]}/page2.html")])
        if p == "/redirect-loop": return self.send(302, "", headers=[("Location", "/redirect-loop")])
        if p == "/cookie/set":
            return self.send(200, "<html><body><p>cookies set</p><a href='/cookie/show'>show</a></body></html>",
                             headers=[("Set-Cookie", "session=abc123; Path=/"), ("Set-Cookie", "pref=dark; Path=/cookie; Max-Age=3600"),
                                      ("Set-Cookie", "other=zzz; Path=/nowhere")])
        if p == "/cookie/show":
            return self.send(200, f"<html><body><p>Cookie header: [{self.headers.get('Cookie', '')}]</p></body></html>")
        if p.startswith("/auth/basic"):
            want = "Basic " + base64.b64encode(b"user:pa55word").decode()
            if self.headers.get("Authorization") != want:
                return self.send(401, "<html><body>auth required</body></html>", headers=[("WWW-Authenticate", 'Basic realm="bce"')])
            return self.send(200, "<html><body><h1>Authorized</h1><p>Welcome, user.</p></body></html>")
        if p == "/gzip":
            data = (PAGE * 3).encode()
            if "gzip" in self.headers.get("Accept-Encoding", ""):
                return self.send(200, gzip.compress(data, mtime=0), headers=[("Content-Encoding", "gzip"), ("Vary", "Accept-Encoding")])
            return self.send(200, data)
        if p == "/deflate":
            data = (PAGE * 2).encode()
            if "deflate" in self.headers.get("Accept-Encoding", ""):
                return self.send(200, zlib.compress(data), headers=[("Content-Encoding", "deflate")])
            return self.send(200, data)
        if p == "/chunked":
            self.send_response(200); self.send_header("Content-Type", "text/plain"); self.send_header("Transfer-Encoding", "chunked"); self.end_headers()
            for i in range(20):
                c = f"chunk {i} {'x' * (i * 37)}\n".encode(); self.wfile.write(b"%x\r\n%s\r\n" % (len(c), c))
            self.wfile.write(b"0\r\n\r\n"); return
        if p in ("/big", "/big.bin", "/textbig.txt"):
            data = TEXTBIG if p == "/textbig.txt" else BIG
            ctype = "text/plain" if p == "/textbig.txt" else "application/octet-stream"
            rng = self.headers.get("Range")
            hdr = [("Accept-Ranges", "bytes"), ("ETag", '"big-1"'), ("Last-Modified", DATE)]
            if rng and rng.startswith("bytes="):
                a, _, b = rng[6:].partition("-"); a = int(a or 0); b = int(b) if b else len(data) - 1
                return self.send(206, data[a:b + 1], ctype, hdr + [("Content-Range", f"bytes {a}-{b}/{len(data)}")])
            return self.send(200, data, ctype, hdr)
        if p == "/etag":
            if self.headers.get("If-None-Match") == '"v1"' or self.headers.get("If-Modified-Since") == DATE:
                self.send_response(304); self.send_header("ETag", '"v1"'); self.send_header("Content-Length", "0"); self.end_headers(); return
            return self.send(200, "etag body\n", "text/plain", [("ETag", '"v1"'), ("Last-Modified", DATE)])
        if p.startswith("/status/"): return self.send(int(p.split("/")[2]), f"status {p.split('/')[2]}\n", "text/plain")
        if p == "/headers" or p == "/echo": return self.echo()
        if p == "/slow": time.sleep(0.3); return self.send(200, "slow\n", "text/plain")
        if p.startswith("/crawl/"):
            name = p.split("/")[2].split(".")[0]
            if name in "abcde" and len(name) == 1: return self.send(200, crawl_page(name))
        if p == "/robots.txt": return self.send(200, "User-agent: *\nDisallow: /private/\n", "text/plain")
        if p == "/img.png":
            return self.send(200, base64.b64decode(b"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="), "image/png")
        if p == "/dir/":
            items = "".join(f'<li><a href="/dir/file{i}.txt">file{i}.txt</a></li>' for i in range(40))
            return self.send(200, f"<html><body><h1>Index of /dir/</h1><ul>{items}</ul></body></html>")
        if p.startswith("/dir/file"): return self.send(200, f"contents of {p}\n" * 20, "text/plain")
        if p.startswith("/static/") and STATIC and ".." not in p:
            import os
            f = os.path.join(STATIC, p[len("/static/"):])
            if os.path.isfile(f):
                with open(f, "rb") as fh: return self.send(200, fh.read(), "application/octet-stream")
        if p == "/tar": return self.send(200, BIG[:100000], "application/x-tar")
        return self.send(404, "<html><body><h1>404 Not Found</h1></body></html>")

class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

STATIC = sys.argv[5] if len(sys.argv) > 5 else None

def main():
    p1, p2, cert, key = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
    s1 = S(("127.0.0.1", p1), H)
    s2 = S(("127.0.0.1", p2), H)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(cert, key)
    s2.socket = ctx.wrap_socket(s2.socket, server_side=True)
    threading.Thread(target=s2.serve_forever, daemon=True).start()
    s1.serve_forever()

main()
