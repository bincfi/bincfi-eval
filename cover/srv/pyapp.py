# SPDX-License-Identifier: BSD-2-Clause
"""bce cover: the Python web service of cover/pyapp.sh, run by uvicorn (uvloop, httptools, websockets), protected.

FastAPI with pydantic validation, orjson responses, SQLite (one file in $PYAPP_DB, WAL, shared by the workers),
cryptography with fixed keys (so every answer is deterministic), streaming, gzip, WebSockets, dependencies,
exception handlers and background tasks. Nothing in a reply depends on the worker that answers it.
"""
import asyncio, datetime, decimal, hashlib, os, re, sqlite3, zlib
from typing import List, Optional

import orjson
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ed25519, x25519, ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM, ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from fastapi import BackgroundTasks, Depends, FastAPI, Header, HTTPException, Query, Request, WebSocket, WebSocketDisconnect
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import ORJSONResponse, PlainTextResponse, StreamingResponse
from pydantic import BaseModel, Field, field_validator

DB = os.environ.get("PYAPP_DB", "pyapp.db")
app = FastAPI(title="bce pyapp", version="1.0", default_response_class=ORJSONResponse)
app.add_middleware(GZipMiddleware, minimum_size=500)


def db():   # the file, in WAL mode, and its tables are made before the workers start (cover/pyapp.sh), not here:
    return sqlite3.connect(DB, timeout=30)   # two workers switching the journal mode at once fail ("database is locked")

SEED = bytes(range(32))
ED = ed25519.Ed25519PrivateKey.from_private_bytes(SEED)
XA, XB = x25519.X25519PrivateKey.from_private_bytes(SEED), x25519.X25519PrivateKey.from_private_bytes(bytes(reversed(SEED)))
P256 = ec.derive_private_key(int.from_bytes(SEED, "big"), ec.SECP256R1())


class Address(BaseModel):
    city: str
    zip: str = Field(pattern=r"^\d{5}$")


class Item(BaseModel):
    name: str = Field(min_length=1, max_length=50)
    price: decimal.Decimal = Field(gt=0, decimal_places=2)
    tags: List[str] = []
    when: Optional[datetime.datetime] = None
    addr: Optional[Address] = None

    @field_validator("name")
    @classmethod
    def no_digits(cls, v):
        if re.search(r"\d", v):
            raise ValueError("digits not allowed")
        return v.strip()


class Teapot(Exception):
    pass


@app.exception_handler(Teapot)
async def teapot(request: Request, exc: Teapot):
    return ORJSONResponse({"error": "teapot", "path": request.url.path}, status_code=418)


def token(x_token: str = Header(default="")):
    if x_token != "s3cret":
        raise HTTPException(401, "bad token")
    return x_token


@app.get("/ping", response_class=PlainTextResponse)
async def ping():
    return "pong"


@app.post("/items")
async def put_item(item: Item):
    with db() as c:
        c.execute("insert or replace into kv values (?, ?)", (item.name, item.model_dump_json()))
    return {"ok": True, "item": item.model_dump(mode="json")}


@app.get("/items/{name}")
async def get_item(name: str):
    with db() as c:
        r = c.execute("select v from kv where k = ?", (name,)).fetchone()
    if not r:
        raise HTTPException(404, "no such item")
    return orjson.loads(r[0])


@app.get("/items")
async def list_items(tag: Optional[str] = None, limit: int = Query(10, ge=1, le=100)):
    with db() as c:
        rows = [orjson.loads(v) for (v,) in c.execute("select v from kv order by k")]
    return [r["name"] for r in rows if tag is None or tag in r["tags"]][:limit]


@app.get("/crypto")
async def crypto(msg: str = "hello"):
    m = msg.encode()
    sig = ED.sign(m)
    ED.public_key().verify(sig, m)
    shared = XA.exchange(XB.public_key())
    key = HKDF(hashes.SHA256(), 32, b"salt", b"info").derive(shared)
    ct = AESGCM(key).encrypt(b"\0" * 12, m, b"aad")
    assert AESGCM(key).decrypt(b"\0" * 12, ct, b"aad") == m
    cc = ChaCha20Poly1305(key).encrypt(b"\1" * 12, m, None)
    pk = PBKDF2HMAC(hashes.SHA512(), 32, b"pbkdf2-salt", 1000).derive(m)
    es = P256.sign(m, ec.ECDSA(hashes.SHA256()))   # random k: verified, not shown
    P256.public_key().verify(es, m, ec.ECDSA(hashes.SHA256()))
    pub = ED.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    return {"ed25519_sig": sig.hex()[:32], "ed25519_pub": pub.hex()[:16], "x25519": shared.hex()[:16], "aesgcm": ct.hex(),
            "chacha": cc.hex(), "pbkdf2": pk.hex()[:16], "ecdsa_verified": True}


@app.get("/work")
async def work(n: int = 200):
    d = {f"k{i}": hashlib.sha256(str(i).encode()).hexdigest() for i in range(n)}
    blob = zlib.compress(orjson.dumps(d, option=orjson.OPT_SORT_KEYS))
    back = orjson.loads(zlib.decompress(blob))
    words = re.findall(r"[a-f]{3,}", "".join(list(d.values())[:50]))
    await asyncio.sleep(0)
    return {"n": len(back), "z": len(blob), "h": hashlib.sha256(blob).hexdigest()[:16], "words": len(words),
            "dec": str(decimal.Decimal(1) / decimal.Decimal(7))}


@app.get("/stream")
async def stream(n: int = 5):
    async def gen():
        for i in range(n):
            await asyncio.sleep(0.01)
            yield f"chunk {i} {hashlib.md5(str(i).encode()).hexdigest()[:8]}\n"
    return StreamingResponse(gen(), media_type="text/plain")


@app.get("/big", response_class=PlainTextResponse)
async def big():
    return "".join(f"line {i} of a long body\n" for i in range(5000))


@app.get("/private")
async def private(t: str = Depends(token)):
    return {"secret": "granted"}


@app.get("/boom")
async def boom(kind: str = "teapot"):
    if kind == "teapot":
        raise Teapot()
    raise RuntimeError("unhandled")


@app.post("/bg/{n}")
async def bg(n: int, tasks: BackgroundTasks):
    def write(k):
        with db() as c:
            c.execute("insert or replace into bg values (?, ?)", (k, f"done {k}"))
    tasks.add_task(write, n)
    return {"queued": n}


@app.get("/bg/{n}")
async def bg_get(n: int):
    with db() as c:
        r = c.execute("select msg from bg where id = ?", (n,)).fetchone()
    return {"msg": r[0] if r else None}


@app.websocket("/ws")
async def ws(sock: WebSocket):
    await sock.accept()
    try:
        while True:
            m = await sock.receive()
            if m.get("text") is not None:
                if m["text"] == "bye":
                    await sock.close(code=4001, reason="bye")
                    return
                await sock.send_text(m["text"].upper())
            elif m.get("bytes") is not None:
                await sock.send_bytes(hashlib.sha256(m["bytes"]).digest())
            elif m["type"] == "websocket.disconnect":
                return
    except WebSocketDisconnect:
        return
