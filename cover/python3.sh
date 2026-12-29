# SPDX-License-Identifier: BSD-2-Clause
# cover/python3.sh -- CPython 3.12 (the interpreter, its ~40 extension modules loaded with dlopen, and the programs
# it runs). binCFI's tests/apps runs one python3 script. Here: the C-heavy stdlib (decimal, hashlib/OpenSSL, zlib,
# bz2, lzma, expat, sqlite3, unicodedata, zoneinfo), ctypes calling back into Python through libffi closures (from
# qsort, from a new C thread, from a C signal handler), threads, signals, fork, multiprocessing with fork, spawn and
# forkserver (spawn and forkserver execute python again), asyncio with TLS, sockets, urllib against the shared
# server, curses on a terminal, the compiler and tracing hooks, imports from zip files, venv (a program run
# through a symlink), the -m tools, and -X perf (the perf trampolines: JIT code, refused in deny mode).
CV_PROGS=(/usr/bin/python3.12)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/sort /usr/bin/tr /usr/bin/env)
CV_MANIFESTS=(python3)
CV_NEEDS=(http)
CV_IGNORE=('*/__pycache__/*' app.pyz)   # pyc bytes and zipapp member times are not ours to fix: their names are printed
CV_FILTER='s/ at 0x[0-9a-f]+/ at 0xADDR/g'   # function addresses in ignored-exception reports
export PYTHONHASHSEED=0
Y() { x python3 -s "$@"; local rc=$?; [ $rc = 0 ] || echo "[python3 rc=$rc]"; }

cv_setup() {
cat > core.py <<'EOF'
import json, re, decimal, fractions, datetime, collections, itertools, functools, struct, array, math, cmath, statistics
import random, hashlib, hmac, base64, binascii, zlib, bz2, lzma, gzip, zipfile, tarfile, io, unicodedata, textwrap
import difflib, string, heapq, bisect, operator, enum, dataclasses, uuid, zoneinfo, codecs
random.seed(1234)
print(json.dumps({"b": [1, 2.5, None, True], "a": {"x": "ü"}}, sort_keys=True, ensure_ascii=False), json.loads('{"k": [1, {"n": null}], "f": 1e300}'))
print(re.findall(r"(?P<w>\w+)@(\w+)\.com", "a@b.com, c@d.com x@y.org"), re.sub(r"(\d+)", lambda m: str(int(m.group(1)) * 2), "a1b22c333"))
print(re.compile(r"(?i)stra(ss|ß)e").search("STRASSE") is not None, re.split(r"\s*[,;]\s*", "a , b;c"), re.fullmatch(r"(a|b)*c{2,3}", "ababccc") is not None)
decimal.getcontext().prec = 50
print(decimal.Decimal(1) / decimal.Decimal(7), decimal.Decimal("1.1") + decimal.Decimal("2.2"), decimal.Decimal(2).sqrt())
print(fractions.Fraction(3, 7) + fractions.Fraction(1, 3), fractions.Fraction("0.125").limit_denominator(10))
d = datetime.datetime(2026, 1, 1, 12, 30, tzinfo=zoneinfo.ZoneInfo("America/New_York"))
print(d.isoformat(), d.astimezone(datetime.timezone.utc).isoformat(), (d + datetime.timedelta(days=200)).strftime("%A %d %B %Y %Z"))
c = collections.Counter("mississippi"); print(sorted(c.items()), collections.deque(range(5), maxlen=3), collections.ChainMap({"a": 1}, {"a": 2, "b": 3})["b"])
print(list(itertools.islice(itertools.permutations("abcd", 2), 5)), list(itertools.accumulate([1, 2, 3, 4], operator.mul)), [(k, len(list(g))) for k, g in itertools.groupby("aabbbc")])
@functools.lru_cache(maxsize=None)
def fib(n): return n if n < 2 else fib(n - 1) + fib(n - 2)
print(fib(200), functools.reduce(operator.add, range(101)), functools.partial(int, base=2)("101101"))
print(struct.pack("<iqdh4s", 1, -2, 3.5, 7, b"ab").hex(), struct.unpack(">IhB", b"\x00\x00\x01\x00\xff\xfe\x07"))
a = array.array("d", [math.sin(i) for i in range(5)]); print(["%.6f" % v for v in a], array.array("H", b"\x01\x02\x03\x04").tolist())
print("%.12f %.12f %s %s" % (math.gamma(5.5), math.lgamma(100), math.isqrt(10**40 + 1), math.comb(60, 30)), cmath.sqrt(-4), "%.6f" % abs(cmath.exp(1j * math.pi) + 1))
print(statistics.mean([1, 2, 3, 4, 10]), statistics.median([3, 1, 2]), "%.6f" % statistics.stdev([1, 2, 3, 4, 10]), statistics.quantiles(range(1, 101), n=4))
print(random.random(), random.randint(1, 10**9), random.sample(range(100), 5), random.choice("abcdef"), "%.6f" % random.gauss(0, 1))
for h in ["md5", "sha1", "sha256", "sha512", "sha3_256", "blake2b", "blake2s", "shake_128", "sm3", "ripemd160"]:
    try: o = hashlib.new(h, b"bce" * 1000); print(h, o.hexdigest(16) if h.startswith("shake") else o.hexdigest()[:32])
    except ValueError as e: print(h, "unavailable")
print(hashlib.pbkdf2_hmac("sha256", b"pw", b"salt", 1000).hex()[:32], hashlib.scrypt(b"pw", salt=b"salt", n=1024, r=8, p=1).hex()[:32], hmac.new(b"k", b"msg", "sha256").hexdigest()[:32])
data = ("lorem ipsum dolor sit amet " * 2000).encode()
for mod in (zlib, bz2, lzma, gzip):
    comp = gzip.compress(data, mtime=0) if mod is gzip else mod.compress(data)
    print(mod.__name__, len(comp), mod.decompress(comp) == data)
print(base64.b85encode(b"binary\x00\xff").decode(), base64.b32decode("MFRGGZDF"), binascii.crc32(data), zlib.adler32(data), binascii.hexlify(b"\x01\xab", "-"))
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr(zipfile.ZipInfo("a.txt", (2026, 1, 1, 0, 0, 0)), "hello zip")
    zi = zipfile.ZipInfo("d/b.bin", (2026, 1, 1, 0, 0, 0)); zi.compress_type = zipfile.ZIP_LZMA; z.writestr(zi, bytes(range(256)) * 10)
print(len(buf.getvalue()), zipfile.ZipFile(buf).namelist(), zipfile.ZipFile(buf).read("d/b.bin")[:4])
tb = io.BytesIO()
with tarfile.open(fileobj=tb, mode="w:xz") as t:
    ti = tarfile.TarInfo("x/y.txt"); payload = b"tar payload\n"; ti.size = len(payload); ti.mtime = 1767225600; t.addfile(ti, io.BytesIO(payload))
tb.seek(0); print([m.name for m in tarfile.open(fileobj=tb, mode="r:xz")])
print([unicodedata.name(ch) for ch in "aΩ€😀"], unicodedata.normalize("NFD", "é") == "e\u0301", unicodedata.category("٣"), unicodedata.numeric("½"), "ǅ".upper(), "ß".casefold(), "ﬁ".upper())
print(textwrap.fill("The quick brown fox jumps over the lazy dog " * 3, width=40))
print("".join(difflib.unified_diff(["a\n", "b\n", "c\n"], ["a\n", "B\n", "c\n", "d\n"], "x", "y")), difflib.SequenceMatcher(None, "abcdef", "abdxef").ratio())
print(string.Template("$who likes $what").substitute(who="bce", what="tests"), "{:>10}|{:^10}|{:<10}|{:+.3e}|{:,}|{:#x}|{:%}".format("r", "c", "l", 12345.678, 10**9, 255, 0.125))
hp = [5, 1, 8, 3, 9, 2]; heapq.heapify(hp); print([heapq.heappop(hp) for _ in range(3)], bisect.bisect_left([1, 3, 5, 7], 4), heapq.nlargest(2, [4, 1, 9, 7]))
class Color(enum.Flag): R = 1; G = 2; B = 4
@dataclasses.dataclass(order=True, frozen=True)
class P: x: int; y: int = 0
print(Color.R | Color.B, list(Color), sorted([P(2, 1), P(1, 5), P(1, 2)]), dataclasses.asdict(P(3)), dataclasses.replace(P(1), y=9))
print(uuid.uuid5(uuid.NAMESPACE_DNS, "bce.example"), uuid.UUID(int=12345678901234567890).hex)
print(codecs.encode("hello", "rot13"), "Ünïcödé".encode("cp1252"), "日本語".encode("shift_jis").hex(), "test".encode("utf-16-le").hex(), "кириллица".encode("koi8_r").hex(), codecs.decode(b"\xff\xfeA\x00", "utf-16"))
EOF
cat > ffi.py <<'EOF'
import ctypes, os
libc = ctypes.CDLL("libc.so.6", use_errno=True); libm = ctypes.CDLL("libm.so.6")
libm.cos.restype = ctypes.c_double; libm.cos.argtypes = [ctypes.c_double]
libm.frexp.restype = ctypes.c_double; libm.frexp.argtypes = [ctypes.c_double, ctypes.POINTER(ctypes.c_int)]
e = ctypes.c_int(); print("%.10f" % libm.cos(1.0), libm.frexp(48.0, ctypes.byref(e)), e.value)
# qsort and bsearch calling a Python comparator: libffi closures, called from libc
CMP = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int))
calls = [0]
def cmp(a, b): calls[0] += 1; return (a[0] > b[0]) - (a[0] < b[0])
cb = CMP(cmp)
arr = (ctypes.c_int * 10)(5, 3, 9, 1, 7, 2, 8, 6, 4, 0); libc.qsort(arr, len(arr), ctypes.sizeof(ctypes.c_int), cb); print("qsort", list(arr), calls[0] > 0)
libc.bsearch.restype = ctypes.c_void_p; key = ctypes.c_int(7)
r = libc.bsearch(ctypes.byref(key), arr, len(arr), ctypes.sizeof(ctypes.c_int), cb); print("bsearch index", (r - ctypes.addressof(arr)) // 4)
class Pt(ctypes.Structure): _fields_ = [("x", ctypes.c_int), ("y", ctypes.c_double), ("name", ctypes.c_char * 8)]
class U(ctypes.Union): _fields_ = [("i", ctypes.c_uint32), ("b", ctypes.c_uint8 * 4)]
p = Pt(1, 2.5, b"pt"); u = U(0x01020304); print(p.x, p.y, p.name, list(u.b), ctypes.sizeof(Pt), Pt.y.offset)
buf = ctypes.create_string_buffer(64); libc.snprintf(buf, 64, b"%d-%s-%.2f-%c", 42, b"str", ctypes.c_double(3.14159), ord("Z")); print(buf.value)
libc.setenv(b"BCE_VAR", b"from-ctypes", 1); libc.getenv.restype = ctypes.c_char_p; print(libc.getenv(b"BCE_VAR"))
fd = libc.open(b"/nonexistent/x", 0); print(fd, os.strerror(ctypes.get_errno()))
# a Python callback run on a thread that C created (pthread_create): the closure takes the GIL from a foreign thread
THR = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p); seen = []
def worker(arg): seen.append(arg); return None
f = THR(worker); tid = ctypes.c_ulong(); libc.pthread_create(ctypes.byref(tid), None, f, ctypes.c_void_p(77)); libc.pthread_join(tid, None); print("pthread callback", seen)
# a C signal handler that is a Python closure (signal(2) from libc, raise(3))
SIG = ctypes.CFUNCTYPE(None, ctypes.c_int); got = []
h = SIG(lambda s: got.append(s)); libc.signal(10, h); getattr(libc, "raise")(10); print("C signal handler", got)
b2 = (ctypes.c_char * 8)(); ctypes.memset(b2, 0x41, 4); ctypes.memmove(ctypes.addressof(b2) + 4, b"WXYZ", 4)
print(ctypes.string_at(b2, 8), ctypes.cast(ctypes.pointer(ctypes.c_int(258)), ctypes.POINTER(ctypes.c_ubyte * 4)).contents[:])
z = ctypes.CDLL("libz.so.1"); z.zlibVersion.restype = ctypes.c_char_p; print("zlib", z.zlibVersion()[:2])
# a callback that raises: ctypes reports it and returns without a value, so only a void callback is well defined
# (a raising qsort comparator returns whatever the stack held: differs with any change of code, binCFI's included)
def bad(s): raise ValueError("from callback")
hb = SIG(bad); libc.signal(12, hb); getattr(libc, "raise")(12); print("after raising callback")
EOF
cat > conc.py <<'EOF'
import threading, queue, concurrent.futures as cf, multiprocessing as mp, signal, subprocess, os, sys, time
from multiprocessing import shared_memory
def sq(x): return x * x
def mp_target(q, n): q.put(sum(range(n)))
def shm_child(name):
    s = shared_memory.SharedMemory(name=name); s.buf[0:1] = b"J"; s.close()
if __name__ == "__main__":
    lock = threading.Lock(); total = [0]; bar = threading.Barrier(4); ev = threading.Event()
    def work(i):
        bar.wait()
        for _ in range(10000):
            with lock: total[0] += 1
        ev.set()
    ts = [threading.Thread(target=work, args=(i,)) for i in range(4)]; [t.start() for t in ts]; [t.join() for t in ts]; print("threads", total[0], ev.is_set())
    q = queue.PriorityQueue(); [q.put(x) for x in [(3, "c"), (1, "a"), (2, "b")]]; print([q.get()[1] for _ in range(3)])
    with cf.ThreadPoolExecutor(8) as ex: print("thread pool", sum(ex.map(sq, range(1000))))
    for method in ("fork", "spawn", "forkserver"):
        ctx = mp.get_context(method)
        with ctx.Pool(3) as pool: r = pool.map(sq, range(50))
        q2 = ctx.Queue(); p = ctx.Process(target=mp_target, args=(q2, 10000)); p.start(); v = q2.get(); p.join()
        print(method, sum(r), v, p.exitcode)
    with cf.ProcessPoolExecutor(2, mp_context=mp.get_context("spawn")) as ex: print("process pool", list(ex.map(sq, [7, 8, 9])))
    with mp.Manager() as m:
        d = m.dict(); l = m.list(range(3)); d["k"] = "v"; l.append(9); print("manager", dict(d), list(l))
    shm = shared_memory.SharedMemory(create=True, size=64); shm.buf[:5] = b"hello"
    p = mp.get_context("spawn").Process(target=shm_child, args=(shm.name,)); p.start(); p.join(); print("shared memory", bytes(shm.buf[:5])); shm.close(); shm.unlink()
    got = []
    signal.signal(signal.SIGUSR1, lambda s, f: got.append("usr1")); os.kill(os.getpid(), signal.SIGUSR1)
    signal.signal(signal.SIGALRM, lambda s, f: got.append("alrm")); signal.setitimer(signal.ITIMER_REAL, 0.05); time.sleep(0.5); print("signals", got)
    r, w = os.pipe(); pid = os.fork()
    if pid == 0:
        os.close(r); os.write(w, b"from child"); os._exit(7)
    os.close(w); data = os.read(r, 100); _, st = os.waitpid(pid, 0); print("fork", data, os.waitstatus_to_exitcode(st))
    print(subprocess.run(["/usr/bin/sort", "-r"], input=b"a\nc\nb\n", capture_output=True).stdout, subprocess.run("echo piped | tr a-z A-Z", shell=True, capture_output=True, text=True).stdout.strip())
    print(subprocess.check_output([sys.executable, "-c", "import sys; print(sys.argv[1:])", "x", "y"], text=True).strip())
EOF
cat > net.py <<'EOF'
import asyncio, ssl, socket, selectors, os, json, urllib.request, urllib.error, http.client, http.server, threading, socketserver
FX = os.environ["CV_FX"]; HTTP = os.environ["CV_HTTP"]; HTTPS = os.environ["CV_HTTPS"]
async def main():
    async def handle(r, w):
        data = await r.readline(); w.write(data.upper()); await w.drain(); w.close()
    srv = await asyncio.start_server(handle, "127.0.0.1", 0); port = srv.sockets[0].getsockname()[1]
    sctx = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH); sctx.load_cert_chain(f"{FX}/server.crt", f"{FX}/server.key")
    tsrv = await asyncio.start_server(handle, "127.0.0.1", 0, ssl=sctx); tport = tsrv.sockets[0].getsockname()[1]
    out = []
    async with srv, tsrv:
        for i in range(5):
            r, w = await asyncio.open_connection("127.0.0.1", port); w.write(f"hello {i}\n".encode()); await w.drain()
            out.append((await r.readline()).decode().strip()); w.close()
        cctx = ssl.create_default_context(cafile=f"{FX}/ca.crt")
        r, w = await asyncio.open_connection("127.0.0.1", tport, ssl=cctx, server_hostname="localhost"); w.write(b"over tls\n"); await w.drain()
        out.append((await r.readline()).decode().strip()); out.append(w.get_extra_info("ssl_object").version()); w.close()
        out.append(await asyncio.gather(*(asyncio.sleep(0.01 * i, result=i) for i in range(5))))
        try: await asyncio.wait_for(asyncio.sleep(5), 0.05)
        except asyncio.TimeoutError: out.append("timeout")
        loop = asyncio.get_running_loop(); out.append(await loop.run_in_executor(None, sum, range(100)))
        proc = await asyncio.create_subprocess_exec("/usr/bin/tr", "a-z", "A-Z", stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE)
        o, _ = await proc.communicate(b"subprocess via asyncio"); out.append(o.decode())
    return out
print(asyncio.run(main()))
a, b = socket.socketpair(); a.sendall(b"pair"); print(b.recv(10)); a.close(); b.close()
u1 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u1.bind(("127.0.0.1", 0)); u2 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u2.sendto(b"dgram", u1.getsockname()); print(u1.recvfrom(10)[0])
sel = selectors.DefaultSelector(); r, w = socket.socketpair(); sel.register(r, selectors.EVENT_READ); w.send(b"x"); print([k.fileobj is r for k, _ in sel.select(1)])
us = os.path.join(os.environ["TMPDIR"], "u.sock"); s = socket.socket(socket.AF_UNIX); s.bind(us); s.listen(); c = socket.socket(socket.AF_UNIX); c.connect(us); conn, _ = s.accept(); c.send(b"unix"); print(conn.recv(10)); os.unlink(us)
print(socket.getaddrinfo("localhost", 80, socket.AF_INET, socket.SOCK_STREAM)[0][4], socket.inet_pton(socket.AF_INET6, "2001:db8::1").hex(), socket.htons(1))
print(json.load(urllib.request.urlopen(HTTP + "/json")))
req = urllib.request.Request(HTTP + "/echo?x=1", data=b"a=1&b=2", headers={"User-Agent": "bce-python"}, method="POST"); e = json.load(urllib.request.urlopen(req)); print(e["method"], e["body_len"], e["body_sha256"][:16])
ctx = ssl.create_default_context(cafile=f"{FX}/ca.crt"); print(urllib.request.urlopen(HTTPS + "/plain.txt", context=ctx).read()[:40])
hc = http.client.HTTPConnection(HTTP.split("//")[1]); hc.request("GET", "/gzip", headers={"Accept-Encoding": "gzip"}); rr = hc.getresponse(); print(rr.status, rr.getheader("Content-Encoding"), len(rr.read()))
try: urllib.request.urlopen(HTTP + "/status/404")
except urllib.error.HTTPError as err: print("HTTPError", err.code)
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"local " + self.path.encode(); self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def log_message(self, *a): pass
srv = socketserver.ThreadingTCPServer(("127.0.0.1", 0), H); t = threading.Thread(target=srv.serve_forever, daemon=True); t.start()
print(urllib.request.urlopen(f"http://127.0.0.1:{srv.server_address[1]}/hi").read()); srv.shutdown()
EOF
cat > data.py <<'EOF'
import sqlite3, xml.etree.ElementTree as ET, xml.dom.minidom, xml.sax, pyexpat, csv, configparser, email, email.policy
import email.mime.multipart, email.mime.text, email.mime.application, html.parser, plistlib, tomllib, pickle, marshal, shelve, dbm, io, os, copy
T = os.environ["TMPDIR"]
db = sqlite3.connect(":memory:")
db.create_function("rev", 1, lambda s: s[::-1], deterministic=True)
class Agg:
    def __init__(self): self.v = []
    def step(self, x): self.v.append(x)
    def finalize(self): return "|".join(map(str, sorted(self.v)))
db.create_aggregate("joined", 1, Agg); db.create_collation("rev_nocase", lambda a, b: (b.lower() > a.lower()) - (b.lower() < a.lower()))
db.execute("create table t(id integer primary key, name text, v real)"); db.executemany("insert into t(name, v) values (?, ?)", [(f"n{i}", i * 1.5) for i in range(100)])
print(db.execute("select rev(name), joined(id % 7) from t where id < 5").fetchall(), db.execute("select count(*), sum(v), avg(v) from t").fetchone(), db.execute("select name from t order by name collate rev_nocase limit 3").fetchall())
db.set_authorizer(lambda *a: sqlite3.SQLITE_OK); db.set_progress_handler(lambda: 0, 100); tr = []; db.set_trace_callback(tr.append); db.execute("select 1"); db.set_trace_callback(None); print("traced", tr)
db.execute("create virtual table f using fts5(body)"); db.executemany("insert into f values (?)", [("binary rewriting with cfi",), ("control flow integrity",)]); print(db.execute("select body from f where f match 'cfi OR integrity' order by rank").fetchall())
with db: db.execute("insert into t(name, v) values ('w', 0)")
print(db.execute("select json_object('a', 1, 'b', json_array(1, 2))").fetchone(), list(db.iterdump())[:3])
bk = sqlite3.connect(os.path.join(T, "bk.db")); db.backup(bk); print(bk.execute("select count(*) from t").fetchone()); bk.close()
xml_text = "<root xmlns:b='urn:b'><item id='1' b:x='y'>one &amp; two</item><item id='2'><![CDATA[<raw>]]></item><!-- c --><?pi data?></root>"
r = ET.fromstring(xml_text); print([(e.tag, e.attrib, e.text) for e in r.iter("item")], ET.tostring(r, encoding="unicode")[:60], r.find("item[@id='2']").text)
print(xml.dom.minidom.parseString(xml_text).toprettyxml(indent=" ")[:120])
events = []; p = pyexpat.ParserCreate(namespace_separator="|")
p.StartElementHandler = lambda n, a: events.append(("s", n)); p.EndElementHandler = lambda n: events.append(("e", n))
p.CharacterDataHandler = lambda d: events.append(("c", d)); p.ProcessingInstructionHandler = lambda t, d: events.append(("pi", t)); p.Parse(xml_text, True); print(events)
class SH(xml.sax.ContentHandler):
    def __init__(self): super().__init__(); self.n = 0
    def startElement(self, name, attrs): self.n += 1
h = SH(); xml.sax.parseString(xml_text.encode(), h); print("sax elements", h.n)
s = io.StringIO(); w = csv.writer(s, quoting=csv.QUOTE_NONNUMERIC); w.writerows([["a", 1, 'q"uote'], ["b, c", 2.5, "x\ny"]]); print(repr(s.getvalue()))
print(list(csv.DictReader(io.StringIO("h1,h2\n1,2\n3,4\n"))), csv.Sniffer().sniff("a;b;c\n1;2;3\n").delimiter)
cp = configparser.ConfigParser(interpolation=configparser.ExtendedInterpolation()); cp.read_string("[a]\nx = 1\ny = ${x}2\n[b]\nz = ${a:y}3\n"); print(cp["b"]["z"], cp.getint("a", "x"), cp.sections())
m = email.mime.multipart.MIMEMultipart(boundary="BCEBOUNDARY"); m["Subject"] = "Tëst ünïcode"; m["From"] = "a@example.invalid"
m.attach(email.mime.text.MIMEText("body text ü", "plain", "utf-8")); m.attach(email.mime.application.MIMEApplication(b"\x00\x01binary", Name="b.bin"))
raw = m.as_bytes(policy=email.policy.SMTP); msg = email.message_from_bytes(raw, policy=email.policy.default)
print(len(raw), msg["Subject"], [q.get_content_type() for q in msg.iter_parts()], msg.get_body(("plain",)).get_content().strip())
class HP(html.parser.HTMLParser):
    def __init__(self): super().__init__(); self.tags = []
    def handle_starttag(self, tag, attrs): self.tags.append((tag, attrs))
hp = HP(); hp.feed("<html><body><a href='x'>l</a><img src=y alt=&quot;q&quot;><br/></body></html>"); print(hp.tags)
pl = plistlib.dumps({"a": [1, 2.5, True], "d": b"\x00\x01", "s": "ü"}, fmt=plistlib.FMT_BINARY); print(len(pl), plistlib.loads(pl), plistlib.dumps({"k": 1}).decode().count("<key>"))
print(tomllib.loads('a = 1\n[t]\nb = "x"\nc = [1, 2]\nd = 1979-05-27T07:32:00Z\n'))
obj = {"t": (1, 2), "s": {3}, "f": 1.5, "b": b"x", "n": None, "nested": [{"k": list(range(3))}]}
for proto in range(0, pickle.HIGHEST_PROTOCOL + 1): assert pickle.loads(pickle.dumps(obj, proto)) == obj
print("pickle ok", len(pickle.dumps(obj, 5)), marshal.loads(marshal.dumps(obj)) == obj, copy.deepcopy(obj) == obj)
with shelve.open(os.path.join(T, "sh")) as sh: sh["k"] = obj
with shelve.open(os.path.join(T, "sh")) as sh: print("shelve", sh["k"] == obj, dbm.whichdb(os.path.join(T, "sh")))
EOF
cat > meta.py <<'EOF'
import ast, dis, sys, gc, weakref, tracemalloc, importlib, importlib.util, zipfile, compileall, py_compile, os, io, faulthandler, inspect, warnings, traceback
src = "def f(a, b=2, *c, d, **e):\n    return [x * a for x in range(b)] + list(c)\nresult = f(3, 4, 5, d=1)\n"
tree = ast.parse(src); print(ast.dump(tree.body[0].args)[:100])
class T(ast.NodeTransformer):
    def visit_BinOp(self, n):
        self.generic_visit(n); return ast.BinOp(n.left, ast.Add(), n.right) if isinstance(n.op, ast.Mult) else n
ns = {}; exec(compile(ast.fix_missing_locations(T().visit(ast.parse(src))), "<t>", "exec"), ns); print(ns["result"])
print(ast.unparse(ast.parse("x = (1 +2)*3 if a else {b: c for b, c in d}")))
s = io.StringIO(); dis.dis(compile("a = b + c * 2", "<d>", "exec"), file=s); print(len([l for l in s.getvalue().splitlines() if l.strip()]))
print(eval("sum(i*i for i in range(10))"), eval(compile("1 << 70", "<e>", "eval")))
events = []
def tracer(frame, event, arg):
    if frame.f_code.co_name == "traced": events.append(event)
    return tracer
def traced(n): return sum(range(n))
sys.settrace(tracer); traced(3); sys.settrace(None); print("trace", events)
prof = []; sys.setprofile(lambda fr, ev, arg: prof.append(ev) if ev.startswith("c_") else None); len([1]); sys.setprofile(None); print("profile", sorted(set(prof)))
gcev = []; gc.callbacks.append(lambda phase, info: gcev.append(phase)); gc.collect(); gc.callbacks.clear(); print("gc", sorted(set(gcev)))
class O: pass
o = O(); fin = []; weakref.finalize(o, fin.append, "finalized"); r = weakref.ref(o); del o; gc.collect(); print(fin, r() is None)
tracemalloc.start(); big = [bytearray(1000) for _ in range(100)]; cur, peak = tracemalloc.get_traced_memory(); tracemalloc.stop(); print("tracemalloc", cur > 100000)
os.makedirs("pkg/sub", exist_ok=True)
with open("pkg/__init__.py", "w") as f: f.write("X = 'pkg'\n")
with open("pkg/sub/__init__.py", "w") as f: f.write("")
with open("pkg/sub/mod.py", "w") as f: f.write("def hello(): return 'hello from mod'\n")
sys.path.insert(0, os.getcwd()); m = importlib.import_module("pkg.sub.mod"); print(m.hello(), importlib.import_module("pkg").X)
spec = importlib.util.spec_from_file_location("loose", "pkg/sub/mod.py"); lm = importlib.util.module_from_spec(spec); spec.loader.exec_module(lm); print(lm.hello())
with zipfile.ZipFile("z.zip", "w") as z: z.writestr(zipfile.ZipInfo("zmod.py", (2026, 1, 1, 0, 0, 0)), "V = 'from zip'\n")
sys.path.insert(0, "z.zip"); print(importlib.import_module("zmod").V)
print(compileall.compile_dir("pkg", quiet=1), py_compile.compile("pkg/sub/mod.py", doraise=True).endswith(".pyc"))
print(sorted(os.path.relpath(os.path.join(d, f)) for d, _, fs in os.walk("pkg") for f in fs if f.endswith(".pyc")))
faulthandler.enable(file=sys.stderr); print("faulthandler", faulthandler.is_enabled()); faulthandler.disable()
print(inspect.signature(ns["f"]), inspect.getsource(traced).strip())
with warnings.catch_warnings(record=True) as w:
    warnings.simplefilter("always"); warnings.warn("careful", DeprecationWarning); print([str(x.message) for x in w])
try: exec("def broken(:\n pass")
except SyntaxError as e: print("SyntaxError", e.lineno, e.offset)
try: 1 / 0
except ZeroDivisionError: print(traceback.format_exc().splitlines()[-1])
def gen(): yield from range(3)
print(list(gen()))
async def co(): return 5
c = co()
try: c.send(None)
except StopIteration as e: print("coroutine", e.value)
def deep(n): return 0 if n == 0 else 1 + deep(n - 1)
sys.setrecursionlimit(20000); print("recursion", deep(15000))
try: deep(10**6)
except RecursionError: print("RecursionError caught")
print(sys.int_info.bits_per_digit, len(str(10**4000)))
EOF
cat > tui.py <<'EOF'
import curses
def main(scr):
    out = []
    if curses.has_colors(): curses.start_color(); curses.init_pair(1, curses.COLOR_RED, curses.COLOR_BLACK)
    h, w = scr.getmaxyx(); out.append(f"size {h}x{w} colors {curses.has_colors()}")
    win = curses.newwin(10, 40, 2, 2); win.box(); win.addstr(1, 1, "binCFI curses test", curses.A_BOLD | curses.color_pair(1)); win.refresh()
    pad = curses.newpad(100, 100)
    for i in range(50): pad.addstr(i, 0, f"line {i}")
    pad.refresh(10, 0, 13, 2, 20, 30); out.append("pad " + pad.instr(12, 0, 7).decode())
    scr.keypad(True); keys = []
    for _ in range(5):
        k = scr.getch(); keys.append(curses.keyname(k).decode())
    out.append("keys " + " ".join(keys))
    scr.nodelay(True); out.append(f"nodelay {scr.getch()}")
    return out
res = curses.wrapper(main)
with open("tui.out", "w") as f: f.write("\n".join(res) + "\n")
EOF
mkdir -p app; printf 'def run():\n    import sys\n    print("zipapp main", sys.argv[1:])\n' > app/main.py
cat > t_mod.py <<'EOF'
import unittest
class TestBce(unittest.TestCase):
    def test_add(self): self.assertEqual(1 + 1, 2)
    def test_fail_expected(self): self.assertRaises(ZeroDivisionError, lambda: 1 / 0)
    @unittest.skip("demonstrating skip")
    def test_skip(self): pass
    @unittest.expectedFailure
    def test_xfail(self): self.assertEqual(1, 2)
EOF
cat > d_mod.py <<'EOF'
def square(x):
    """
    >>> square(3)
    9
    >>> [square(i) for i in range(4)]
    [0, 1, 4, 9]
    """
    return x * x
EOF
printf 'x = 1 + 2\nprint(f"{x!r:>4}")\n' > tok.py
}

sc_stdlib_core()  { Y core.py; }
sc_ctypes_ffi()   { Y ffi.py; }
sc_concurrency()  { Y conc.py; }
sc_net_tls()      { Y net.py; }
sc_data_formats() { Y data.py; }
sc_compiler_import() { Y meta.py; }
sc_curses_pty() {   # keystrokes a b c, Up, q: on a terminal (curses needs a real TERM)
  printf 'abc\033[Aq' > keys.in; CV_PTY_IN=keys.in TERM=xterm-256color xpty python3 -s tui.py; echo "rc=$?"; cat tui.out; rm -f keys.in; }
sc_venv_symlink() { # a venv's python is a symlink to the system one; run directly and executed from python
  Y -m venv --without-pip venv; ls venv/bin | sort; sed -E 's/^(version|executable|command) = .*/\1 = .../' venv/pyvenv.cfg | sort
  x venv/bin/python -c 'import sys; print("in venv", sys.prefix != sys.base_prefix, sys.executable.endswith("venv/bin/python"))'
  Y -c 'import subprocess; print(subprocess.run(["venv/bin/python", "-c", "import sys, ssl; print(sys.prefix != sys.base_prefix, ssl.OPENSSL_VERSION[:7])"], capture_output=True, text=True).stdout.strip())'; }
sc_m_tools() {
  echo '{"b": 1, "a": [1, 2, {"c": null}]}' | Y -m json.tool --sort-keys; Y -m tokenize tok.py | sed 's/^tok.py://' | head -8
  Y -m zipapp app -o app.pyz -m "main:run" -p "/usr/bin/env python3"; Y app.pyz one two; Y -m zipfile -l app.pyz | awk '{print $1}'
  Y -m unittest -v t_mod 2>&1 | sed -E 's/in [0-9.]+s/in Ns/'; Y -m doctest -v d_mod.py | tail -3; echo aGVsbG8gYmNl | Y -m base64 -d; echo
  Y -m calendar 2026 2; Y -m dis tok.py | grep -c -E 'LOAD|STORE|CALL'; Y -m pickletools <(printf '\x80\x05K\x01.') 2>&1 | tail -2
  Y -c 'import sysconfig; print(sysconfig.get_config_var("SOABI"), sysconfig.get_platform())'; Y -m site | grep -c sys.path; Y -E -I -c 'import sys; print(sys.flags.isolated, sys.flags.ignore_environment)'; }
sc_perf_trampoline() { # -X perf: CPython writes a trampoline per Python function into executable memory it allocates (JIT code)
  Y -X perf -c 'import os, sys; open(os.environ["TMPDIR"] + "/pid", "w").write(str(os.getpid()))
def f(n): return n if n < 2 else f(n - 1) + f(n - 2)
print(f(20), sys.is_stack_trampoline_active())'; rm -f "/tmp/perf-$(cat "$TMPDIR/pid" 2>/dev/null).map"
  Y -c 'import os, sys; open(os.environ["TMPDIR"] + "/pid", "w").write(str(os.getpid())); sys.activate_stack_trampoline("perf"); print(sum(range(10)), sys.is_stack_trampoline_active()); sys.deactivate_stack_trampoline(); print(sys.is_stack_trampoline_active())'
  rm -f "/tmp/perf-$(cat "$TMPDIR/pid" 2>/dev/null).map"; }
