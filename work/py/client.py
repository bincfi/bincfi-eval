# SPDX-License-Identifier: BSD-2-Clause
import httpx, sys, json, concurrent.futures as cf
base = sys.argv[1]
out = []
with httpx.Client(base_url=base, timeout=10) as c:
    out.append(c.get("/ping").text)
    out.append(c.post("/items", json={"name": "apple", "price": "1.25", "tags": ["a", "b"], "when": "2024-01-02T03:04:05Z"}).json())
    out.append(c.post("/items", json={"name": "b4d", "price": "x"}).status_code)
    out.append(sorted(e["loc"][-1] for e in c.post("/items", json={"name": "b4d", "price": "x"}).json()["detail"]))
    out.append(c.get("/items/apple").json())
    out.append(c.get("/items/none").status_code)
    out.append(c.get("/work", params={"n": 500}).json()["n"])
    out.append(c.get("/openapi.json").json()["info"])
def hit(i):
    with httpx.Client(base_url=base, timeout=10) as c:
        return sum(c.get("/work", params={"n": 50}).status_code == 200 for _ in range(20))
with cf.ThreadPoolExecutor(16) as ex: out.append(sum(ex.map(hit, range(16))))
print(json.dumps(out, sort_keys=True))
