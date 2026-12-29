# SPDX-License-Identifier: BSD-2-Clause
import asyncio, hashlib, json, os, sqlite3, ssl, zlib, re, decimal, datetime
from typing import List, Optional
import orjson
from fastapi import FastAPI, HTTPException
from fastapi.responses import ORJSONResponse, PlainTextResponse
from pydantic import BaseModel, Field, field_validator
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.fernet import Fernet

app = FastAPI(default_response_class=ORJSONResponse)
db = sqlite3.connect(":memory:", check_same_thread=False)
db.execute("create table kv(k text primary key, v text)")
KEY = ec.generate_private_key(ec.SECP256R1())
F = Fernet(Fernet.generate_key())

class Item(BaseModel):
    name: str = Field(min_length=1, max_length=50)
    price: decimal.Decimal
    tags: List[str] = []
    when: Optional[datetime.datetime] = None
    @field_validator("name")
    @classmethod
    def no_digits(cls, v):
        if re.search(r"\d", v): raise ValueError("digits not allowed")
        return v

@app.get("/ping", response_class=PlainTextResponse)
async def ping(): return "pong"

@app.post("/items")
async def items(item: Item):
    db.execute("insert or replace into kv values(?,?)", (item.name, item.model_dump_json()))
    return {"ok": True, "n": db.execute("select count(*) from kv").fetchone()[0], "item": item.model_dump(mode="json")}

@app.get("/items/{name}")
async def get_item(name: str):
    r = db.execute("select v from kv where k=?", (name,)).fetchone()
    if not r: raise HTTPException(404, "nope")
    return orjson.loads(r[0])

@app.get("/work")
async def work(n: int = 200):
    d = {f"k{i}": hashlib.sha256(str(i).encode()).hexdigest() for i in range(n)}
    blob = zlib.compress(orjson.dumps(d))
    sig = KEY.sign(blob, ec.ECDSA(hashes.SHA256()))
    KEY.public_key().verify(sig, blob, ec.ECDSA(hashes.SHA256()))
    tok = F.encrypt(blob[:64]); assert F.decrypt(tok) == blob[:64]
    await asyncio.sleep(0)
    return {"n": len(d), "z": len(blob), "h": hashlib.sha256(blob).hexdigest()[:16]}
