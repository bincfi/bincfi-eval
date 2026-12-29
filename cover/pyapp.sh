# SPDX-License-Identifier: BSD-2-Clause
# cover/pyapp.sh -- a Python web service as deployed: FastAPI on uvicorn (uvloop, httptools, websockets; 2 worker
# processes) on Ubuntu's python3.12, with pydantic validation, orjson, SQLite, cryptography (Ed25519, X25519, HKDF,
# AES-GCM, ChaCha20-Poly1305, PBKDF2, ECDSA: Rust and OpenSSL), streaming, gzip, WebSockets, dependencies, exception
# handlers and background tasks (cover/srv/pyapp.py); over plain HTTP and over TLS (Python's ssl); concurrent load
# from threads and from asyncio; worker restarts (HUP) and a graceful stop. python3.12 runs protected, with the
# packages' compiled modules (CV_MANIFESTS) and the worker processes it spawns; the client is cover/srv/pyclient.py
# (httpx, websockets; original). The venv is work/pyapp/venv, made by cover/srv/mkpyvenv.sh (exact versions; uv and
# network needed): without it the app is SKIP (not installed).
V=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/work/pyapp/venv
SP=$V/lib/python3.12/site-packages
CV_PROGS=("$V/bin/python")
CV_MANIFESTS=(python3 "$SP/_cffi_backend.*.so" "$SP/cryptography/hazmat/bindings/*.so" "$SP/httptools/parser/*.so" "$SP/orjson/*.so"
              "$SP/pydantic_core/*.so" "$SP/uvloop/*.so" "$SP/websockets/*.so")
CV_TIMEOUT=600

cv_setup() {
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 -subj /CN=bce-py-ca 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj /CN=localhost 2> /dev/null
  printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > srv.ext
  openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -set_serial 1 -out srv.pem -days 3650 -extfile srv.ext 2> /dev/null; rm -f srv.csr srv.ext
}
up() {   # [uvicorn args] -> the service on $CV_PORT, protected, 2 workers; its database made first (original Python)
  "$V/bin/python" -I -c 'import sys, sqlite3; c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=wal")
c.execute("create table kv (k text primary key, v text)"); c.execute("create table bg (id integer primary key, msg text)"); c.commit()' "$TMPDIR/pyapp.db"
  PYAPP_DB=$TMPDIR/pyapp.db xb "$V/bin/python" -m uvicorn pyapp:app --app-dir "$CV_ROOT/cover/srv" --host 127.0.0.1 --port "$CV_PORT" \
    --workers 2 --loop uvloop --http httptools --ws websockets-sansio --no-access-log --timeout-graceful-shutdown 10 "$@"
  UVPID=$!; cv_wait_port "$CV_PORT" 600; local i; for i in $(seq 1 300); do workers > /dev/null && break; sleep 0.1; done; }
workers() { [ "$(pgrep -P "$UVPID" -f 'multiprocessing.spawn|uvicorn' | wc -l)" -ge 2 ]; }   # the spawned workers are up
down() { kill -TERM "$UVPID"; cv_exit "$UVPID" 60; echo "uvicorn exit status: $?"; }
cl() { "$V/bin/python" -I "$CV_ROOT/cover/srv/pyclient.py" "$@" 2>&1; }

sc_api() {
  up; cl api "http://127.0.0.1:$CV_PORT"; step "WebSocket"; cl ws "http://127.0.0.1:$CV_PORT"; down; }
sc_tls() {
  up --ssl-keyfile "$PWD/srv.key" --ssl-certfile "$PWD/srv.pem"; local U=https://localhost:$CV_PORT
  cl api "$U" "$PWD/ca.pem" | grep -E '^(ping|post|crypto|stream|gzip|errors|unhandled)'; step "WebSocket over TLS"; cl ws "$U" "$PWD/ca.pem"
  echo | openssl s_client -connect 127.0.0.1:$CV_PORT -CAfile ca.pem -servername localhost 2> /dev/null | grep -aE '^New, TLSv1\.[0-9]|Verify return code'
  down; }
sc_load() {
  up; local U=http://127.0.0.1:$CV_PORT i
  step "16 threads x 30 requests, 200 concurrent async requests"; cl load "$U" 16 30
  step "worker restart (HUP), then more load"; kill -HUP "$UVPID"
  for i in $(seq 1 100); do [ "$(curl -s "$U/ping")" = pong ] && break; sleep 0.1; done; sleep 1; workers && echo "2 workers"
  cl load "$U" 8 20
  step "graceful stop with requests in flight"
  ( curl -s "$U/stream?n=50" | wc -l ) > "$TMPDIR/inflight" & local c=$!; sleep 0.1
  down; wait $c; cat "$TMPDIR/inflight"; }
