# SPDX-License-Identifier: BSD-2-Clause
# cover/node.sh -- Node.js 18 (Ubuntu's nodejs + libnode109) as a cloud service: an HTTP/1.1, HTTPS and HTTP/2
# server under load from original clients, crypto and TLS from the OpenSSL inside libnode, zlib and brotli, streams
# and the file system, worker threads, child processes (followed), WebAssembly, Intl (ICU), and compute that gets
# V8's optimizing compiler going (TurboFan, regular expressions). Opted in to V8 as deployed (`bincfi jit enable
# /usr/bin/node`, CV_JIT); one scenario runs with --jitless. Native addons that use V8's C++ API are a known gap
# (binCFI docs/jit-status.md N4); none is used here.
CV_PROGS=(/usr/bin/node)
CV_PREWARM=(/usr/bin/dash /usr/bin/ls /usr/bin/sha256sum)
CV_JIT=("/usr/bin/node:")
CV_TIMEOUT=600

cv_setup() {
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout key.pem -out cert.pem -days 3650 -subj /CN=127.0.0.1 \
    -addext subjectAltName=IP:127.0.0.1 2> /dev/null
  seq 1 200000 > big.txt
  cat > server.js <<'EOF'
// HTTP/1.1 + HTTPS + HTTP/2 on one process; routes exercise JSON, crypto, zlib, streams, fs and workers.
const http = require('http'), https = require('https'), http2 = require('http2'), fs = require('fs'),
      zlib = require('zlib'), crypto = require('crypto'), { Worker } = require('worker_threads');
const [port, tport, h2port] = process.argv.slice(2).map(Number);
const opts = { key: fs.readFileSync('key.pem'), cert: fs.readFileSync('cert.pem') };
const store = new Map();
function route(method, url, body, res) {
  const u = new URL(url, 'http://x');
  if (u.pathname === '/json') return res(200, 'application/json', JSON.stringify({ n: 42, list: [...Array(5).keys()], q: u.searchParams.get('q') }));
  if (u.pathname === '/kv' && method === 'PUT') { store.set(u.searchParams.get('k'), body); return res(201, 'text/plain', 'stored\n'); }
  if (u.pathname === '/kv') return store.has(u.searchParams.get('k')) ? res(200, 'text/plain', store.get(u.searchParams.get('k'))) : res(404, 'text/plain', 'missing\n');
  if (u.pathname === '/hash') return res(200, 'text/plain', ['sha256', 'sha512', 'sha3-256', 'blake2b512'].map(a => a + ' ' + crypto.createHash(a).update(body).digest('hex')).join('\n') + '\n');
  if (u.pathname === '/gzip') return res(200, 'application/octet-stream', zlib.gzipSync(fs.readFileSync('big.txt'), { level: 9 }));
  if (u.pathname === '/brotli') return res(200, 'application/octet-stream', zlib.brotliCompressSync(fs.readFileSync('big.txt')));
  if (u.pathname === '/primes') {   // CPU work in a worker thread
    const w = new Worker('const {parentPort,workerData}=require("worker_threads");let c=0;for(let i=2;i<workerData;i++){let p=true;for(let j=2;j*j<=i;j++)if(i%j===0){p=false;break}if(p)c++}parentPort.postMessage(c)', { eval: true, workerData: Number(u.searchParams.get('n')) });
    return w.on('message', c => res(200, 'text/plain', `primes ${c}\n`)); }
  if (u.pathname === '/stream') { res(200, 'text/plain', null); return; }
  res(404, 'text/plain', 'no route\n');
}
function handler(req, res) {
  const chunks = []; req.on('data', c => chunks.push(c)); req.on('end', () => {
    if (req.url === '/stream') { res.writeHead(200, { 'content-type': 'text/plain' }); return fs.createReadStream('big.txt').pipe(res); }
    route(req.method, req.url, Buffer.concat(chunks).toString(), (code, type, body) => { res.writeHead(code, { 'content-type': type }); res.end(body); }); }); }
http.createServer(handler).listen(port, '127.0.0.1');
https.createServer(opts, handler).listen(tport, '127.0.0.1');
http2.createSecureServer({ ...opts, allowHTTP1: false }, handler).listen(h2port, '127.0.0.1');
process.on('SIGTERM', () => { console.log('stopping'); process.exit(0); });
console.log('listening');
EOF
  cat > compute.js <<'EOF'
// Hot loops for TurboFan, regular expressions (irregexp), JSON, typed arrays, BigInt, Intl, classes and closures.
function fib(n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
let s = 0; for (let i = 0; i < 3e6; i++) s = (s + i * i) % 1000003; console.log('loop', s, 'fib', fib(27));
const text = require('fs').readFileSync('big.txt', 'utf8');
console.log('regex', (text.match(/^1\d*7$/gm) || []).length, text.replace(/(\d)(\d)/g, '$2$1').length, /^(a+)+$/.test('a'.repeat(20) + '!'));
const big = { items: Array.from({ length: 20000 }, (_, i) => ({ id: i, name: 'item' + i, tags: ['a', 'b', String(i % 7)] })) };
const js = JSON.stringify(big); console.log('json', js.length, JSON.parse(js).items.filter(x => x.tags[2] === '3').length);
const f = new Float64Array(1 << 16).map((_, i) => Math.sin(i)); console.log('typed', f.reduce((a, b) => a + b).toFixed(6));
console.log('bigint', (2n ** 521n - 1n) % 1000000007n);
console.log('intl', new Intl.NumberFormat('de-DE', { style: 'currency', currency: 'EUR' }).format(1234567.891),
            new Intl.DateTimeFormat('ja-JP', { timeZone: 'UTC', dateStyle: 'full' }).format(new Date(Date.UTC(2026, 11, 28))),
            ['ä', 'a', 'z', 'Ö'].sort(new Intl.Collator('de').compare).join(''));
class Shape { area() { return 0 } } class Sq extends Shape { constructor(s) { super(); this.s = s } area() { return this.s ** 2 } }
class Ci extends Shape { constructor(r) { super(); this.r = r } area() { return Math.PI * this.r ** 2 } }
let a = 0; for (let i = 0; i < 2e6; i++) a += (i & 1 ? new Sq(i % 10) : new Ci(i % 10)).area(); console.log('poly', a.toFixed(3));
const m = new Map(); for (let i = 0; i < 2e5; i++) m.set('k' + (i % 5000), i); console.log('map', m.size, [...m.values()].reduce((x, y) => x + y));
(async () => { const r = await Promise.all([1, 2, 3].map(async x => x * 2)); console.log('async', r.join(',')); })();
EOF
  cat > wasm.js <<'EOF'
// A module (bytes from a small assembler): add, a loop that sums 1..n (i32, wraps), and an out-of-bounds load that traps.
const bytes = new Uint8Array([0,97,115,109,1,0,0,0,1,12,2,96,2,127,127,1,127,96,1,127,1,127,3,4,3,0,1,1,5,3,1,0,1,7,20,3,3,97,100,100,0,0,3,115,117,109,0,1,4,116,114,97,112,0,2,10,51,3,7,0,32,0,32,1,106,11,33,1,1,127,2,64,3,64,32,0,69,13,1,32,1,32,0,106,33,1,32,0,65,1,107,33,0,12,0,11,11,32,1,11,7,0,32,0,40,2,0,11]);
WebAssembly.instantiate(bytes).then(({ instance: { exports: e } }) => {
  console.log('add', e.add(40, 2), 'sum', e.sum(100000));
  try { e.trap(1 << 20); } catch (err) { console.log('trap', err.constructor.name, err.message); }
});
EOF
  cat > child.js <<'EOF'
const cp = require('child_process'), util = require('util');
console.log(cp.execSync('echo from shell; ls big.txt').toString().trim());
const r = cp.spawnSync('/usr/bin/sha256sum', ['big.txt']); console.log(r.status, r.stdout.toString().split(' ')[0]);
(async () => {   // one after the other, so the output order is fixed
  await util.promisify(cp.exec)('exit 3').catch(e => console.log('exit code', e.code));
  const c = cp.fork(__dirname + '/forked.js'); console.log('fork said', JSON.stringify(await new Promise(ok => c.on('message', ok))));
  await new Promise(ok => c.on('exit', ok)); console.log('fork exited');
})();
EOF
  echo "process.send({ from: 'child', sum: [1,2,3].reduce((a,b)=>a+b) }, () => process.exit(0))" > forked.js
}
N=/usr/bin/node
srv() { xb $N server.js "$CV_PORT" "$CV_PORT2" "$((CV_PORT2 + 1))"; SRV=$!; cv_wait_port "$CV_PORT"; cv_wait_port "$CV_PORT2"; cv_wait_port "$((CV_PORT2 + 1))"; }
C=(curl -s --max-time 30)

sc_http_api() {   # protected server, original curl
  srv; "${C[@]}" "http://127.0.0.1:$CV_PORT/json?q=hello"; echo
  "${C[@]}" -X PUT --data 'value-1' "http://127.0.0.1:$CV_PORT/kv?k=a"; "${C[@]}" "http://127.0.0.1:$CV_PORT/kv?k=a"; echo; "${C[@]}" -w '%{http_code}\n' "http://127.0.0.1:$CV_PORT/kv?k=zz"
  "${C[@]}" --data-binary @big.txt "http://127.0.0.1:$CV_PORT/hash"
  "${C[@]}" "http://127.0.0.1:$CV_PORT/gzip" | gunzip | sha256sum; "${C[@]}" "http://127.0.0.1:$CV_PORT/brotli" | wc -c
  "${C[@]}" "http://127.0.0.1:$CV_PORT/stream" | sha256sum; "${C[@]}" "http://127.0.0.1:$CV_PORT/primes?n=300000"
  step "100 parallel requests"; seq 1 100 | xargs -P 20 -I{} curl -s -o "$TMPDIR/p{}.json" "http://127.0.0.1:$CV_PORT/json?q={}"; cat "$TMPDIR"/p*.json | sha256sum; cv_stop $SRV; }
sc_tls_http2() {
  srv; "${C[@]}" --cacert cert.pem "https://127.0.0.1:$CV_PORT2/json?q=tls"; echo
  "${C[@]}" --cacert cert.pem --tlsv1.3 --tls-max 1.3 -w ' %{ssl_verify_result} %{http_version}\n' "https://127.0.0.1:$CV_PORT2/json"
  "${C[@]}" --cacert cert.pem --http2 -w ' %{http_version}\n' "https://127.0.0.1:$((CV_PORT2 + 1))/json?q=h2"
  "${C[@]}" --cacert cert.pem --http2 "https://127.0.0.1:$((CV_PORT2 + 1))/stream" | sha256sum
  "${C[@]}" --cacert cert.pem --http2 --data-binary @big.txt "https://127.0.0.1:$((CV_PORT2 + 1))/hash" | head -2; cv_stop $SRV; }
sc_compute_jit() { x $N compute.js; }
sc_compute_jitless() { x $N --jitless compute.js; }
sc_wasm() { x $N wasm.js; x $N --jitless wasm.js 2>&1 | head -3; }
sc_crypto_zlib() {
  x $N -e '
const c = require("crypto"), z = require("zlib");
const key = c.scryptSync("pw", "salt", 32), iv = Buffer.alloc(12, 1);
const e = c.createCipheriv("aes-256-gcm", key, iv); const ct = Buffer.concat([e.update("secret text"), e.final()]);
const d = c.createDecipheriv("aes-256-gcm", key, iv); d.setAuthTag(e.getAuthTag()); console.log("gcm", Buffer.concat([d.update(ct), d.final()]).toString());
console.log("chacha", c.createCipheriv("chacha20-poly1305", key, iv, { authTagLength: 16 }).update("x").toString("hex"));
const { publicKey, privateKey } = c.generateKeyPairSync("ed25519"); const sig = c.sign(null, Buffer.from("m"), privateKey); console.log("ed25519", c.verify(null, Buffer.from("m"), publicKey, sig));
const ec = c.generateKeyPairSync("ec", { namedCurve: "P-256" }); console.log("ecdsa", c.verify("sha256", Buffer.from("m"), ec.publicKey, c.sign("sha256", Buffer.from("m"), ec.privateKey)));
console.log("pbkdf2", c.pbkdf2Sync("pw", "salt", 100000, 32, "sha512").toString("hex"), "hkdf", Buffer.from(c.hkdfSync("sha256", "k", "s", "i", 16)).toString("hex"));
const data = Buffer.from("x".repeat(100000) + "y".repeat(50000));
for (const [n, f, g] of [["deflate", z.deflateSync, z.inflateSync], ["gzip", z.gzipSync, z.gunzipSync], ["brotli", z.brotliCompressSync, z.brotliDecompressSync]])
  console.log(n, f(data).length, g(f(data)).equals(data));
'; }
sc_child_process() { x $N child.js; }
sc_fs_streams() {
  x $N -e '
const fs = require("fs"), { pipeline, Transform } = require("stream"), readline = require("readline");
const up = new Transform({ transform(c, e, cb) { cb(null, c.toString().toUpperCase()); } });
pipeline(fs.createReadStream("big.txt"), up, require("zlib").createGzip(), fs.createWriteStream("big.gz"), (err) => {
  console.log("pipeline", err ? err.message : "ok", fs.statSync("big.gz").size > 0);
  const rl = readline.createInterface({ input: fs.createReadStream("big.txt") }); let n = 0, s = 0;
  rl.on("line", l => { n++; s += Number(l) % 7; }).on("close", () => { console.log("lines", n, s);
    fs.mkdirSync("d/e/f", { recursive: true }); fs.writeFileSync("d/e/f/x.txt", "hi"); console.log(fs.readdirSync("d", { recursive: true }).sort().join(","));
    fs.promises.readFile("d/e/f/x.txt", "utf8").then(t => console.log("promise", t)); });
});'; }
