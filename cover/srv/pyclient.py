# SPDX-License-Identifier: BSD-2-Clause
"""bce cover: the client of cover/pyapp.sh (original Python from the same venv): httpx and websockets.

  pyclient.py api BASE [CAFILE]     the service's features, one line each
  pyclient.py ws BASE [CAFILE]      WebSocket text, binary and close frames (BASE http(s)://...; ws(s):// derived)
  pyclient.py load BASE THREADS N   THREADS threads x N requests, plus 200 concurrent async requests; prints totals
"""
import asyncio, concurrent.futures as cf, gzip, hashlib, json, ssl, sys

import httpx
from websockets.sync.client import connect

mode, base = sys.argv[1], sys.argv[2]


def show(*a):
    print(*(json.dumps(x, sort_keys=True) if not isinstance(x, str) else x for x in a))


def api(ca):
    with httpx.Client(base_url=base, timeout=20, verify=ca or True) as c:
        show("ping", c.get("/ping").text)
        r = c.post("/items", json={"name": " apple ", "price": "1.25", "tags": ["a", "b"], "when": "2026-01-02T03:04:05Z",
                                    "addr": {"city": "Oslo", "zip": "01234"}})
        show("post", r.status_code, r.json())
        c.post("/items", json={"name": "pear", "price": "2.50", "tags": ["b"]})
        r = c.post("/items", json={"name": "b4d", "price": "-1", "addr": {"city": "X", "zip": "12"}})
        show("invalid", r.status_code, sorted((".".join(map(str, e["loc"])), e["type"]) for e in r.json()["detail"]))
        show("get", c.get("/items/apple").json()); show("missing", c.get("/items/none").status_code, c.get("/items/none").json())
        show("list", c.get("/items").json(), c.get("/items", params={"tag": "a"}).json(), c.get("/items", params={"limit": 0}).status_code)
        show("crypto", c.get("/crypto", params={"msg": "bce"}).json())
        show("work", c.get("/work", params={"n": 500}).json())
        r = c.get("/stream", params={"n": 6})
        show("stream", r.headers.get("transfer-encoding"), r.text.splitlines())
        r = c.get("/big", headers={"Accept-Encoding": "gzip"})
        show("gzip", r.headers.get("content-encoding"), hashlib.md5(r.content).hexdigest(), len(r.content.splitlines()))
        show("auth", c.get("/private").status_code, c.get("/private", headers={"X-Token": "s3cret"}).json())
        show("errors", c.get("/boom").status_code, c.get("/boom").json())
        with httpx.Client(base_url=base, timeout=20, verify=ca or True) as c1:   # uvicorn closes the connection after a 500
            show("unhandled", c1.get("/boom", params={"kind": "x"}).status_code)
        show("bg", c.post("/bg/7").json())
        for _ in range(100):
            if c.get("/bg/7").json()["msg"]:
                break
        show("bg", c.get("/bg/7").json())
        o = c.get("/openapi.json").json()
        show("openapi", o["info"], sorted(o["paths"]))


def ws(ca):
    url = base.replace("http", "ws", 1) + "/ws"
    ctx = ssl.create_default_context(cafile=ca) if url.startswith("wss") else None
    with connect(url, ssl=ctx) as s:
        s.send("hello"); show("text", s.recv())
        s.send("ünïcode ✓"); show("text", s.recv())
        s.send(b"\x00\x01binary"); show("binary", s.recv().hex()[:16])
        s.send("x" * 100000); show("large", len(s.recv()))
        s.send("bye")
        try:
            s.recv()
        except Exception as e:
            show("closed", type(e).__name__, s.close_code, s.close_reason)


def load(threads, n):
    def hit(i):
        ok = 0
        with httpx.Client(base_url=base, timeout=30) as c:
            for j in range(n):
                r = c.get("/work", params={"n": 20 + (i * n + j) % 30})
                ok += r.status_code == 200 and r.json()["n"] == 20 + (i * n + j) % 30
        return ok
    with cf.ThreadPoolExecutor(threads) as ex:
        show("threads", threads * n, sum(ex.map(hit, range(threads))))

    async def many():
        async with httpx.AsyncClient(base_url=base, timeout=30, limits=httpx.Limits(max_connections=50)) as c:
            rs = await asyncio.gather(*(c.get("/crypto", params={"msg": f"m{i}"}) for i in range(200)))
            return sum(r.status_code == 200 for r in rs), len({r.json()["aesgcm"] for r in rs})
    show("async", 200, *asyncio.run(many()))


if mode == "api":
    api(sys.argv[3] if len(sys.argv) > 3 else None)
elif mode == "ws":
    ws(sys.argv[3] if len(sys.argv) > 3 else None)
else:
    load(int(sys.argv[3]), int(sys.argv[4]))
