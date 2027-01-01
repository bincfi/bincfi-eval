# Cloud software coverage (the `cloud` group): binCFI [#54](https://github.com/bincfi/binCFI/pull/54) System-wide bincfid: one service for every user (packaged Varnish, #34)

- merge commit: [`30a5a20`](https://github.com/bincfi/binCFI/commit/30a5a205ee60d89656c7ffdea8f2a218c7c25f20) (merged 2027-01-01T03:25:38Z)
- verdict: **cloud: NEW FAILURES 2**, 96 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/53128443640 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | NEW FAILURES 2 | 96 | 98 | 2 | 14263 MB | 4114 MB |

# binCFI functionality report: f30a5a2

| | |
|---|---|
| binCFI | `30a5a20 Merge pull request #54 from bincfi/system-bincfid (2026-12-31)` |
| variant | `f30a5a2` (store `v/f30a5a2/store`, loader `~/bce-f30a5a2`) |
| scenarios | `bce test f30a5a2 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2027-01-01T11:41:06+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-cloud on f30a5a2 (2027-01-01T11:41:06+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 44m21s exit 0; total 44m21s finished 2027-01-01T11:41:06+00:00 |

## Verdict

**2 new failures** (failing under f30a5a2, passing on the original binaries, not explained in `expected/cover.known`): `node/wasm`, `pyapp/load`. Each is analysed below.

- Scenario verdicts: PASS 96, JIT 1, NONDET 1
- New: 2; flaky (new, but passed when re-run alone): 1; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## New failures

These need a person: a binCFI regression, a gap no one has met before, or a scenario that is flaky in a new way. The likely cause comes from code shape and is a hint, not a diagnosis.

### `node/wasm`: JIT

Difference, original vs protected (first 40 lines of `runs/f30a5a2/cover/node/wasm/diff`):

```
--- orig/rclog
+++ prot/rclog
@@ -1,2 +1,2 @@
-1 node 0
+1 node 134
 2 node 1
--- orig/stdout
+++ prot/stdout
@@ -1,5 +1,3 @@
-add 42 sum 705082704
-trap RuntimeError memory access out of bounds
 Warning: disabling flag --expose_wasm due to conflicting flags
 /tmp/bce-cover-f30a5a2/w/work/wasm.js:3
 WebAssembly.instantiate(bytes).then(({ instance: { exports: e } }) => {
--- orig/stderr
+++ prot/stderr
@@ -0,0 +1,37 @@
+
+<--- Last few GCs --->
+
+[102922:0x555586763220]       34 ms: Scavenge 2.2 (3.3) -> 1.7 (3.8) MB, 0.7 / 0.0 ms  (average mu = 1.000, current mu = 1.000) allocation failure; 
+[102922:0x555586763220]       68 ms: Scavenge 2.9 (4.0) -> 2.6 (4.5) MB, 1.0 / 0.0 ms  (average mu = 1.000, current mu = 1.000) allocation failure; 
+
+
+<--- JS stacktrace --->
+
+FATAL ERROR: WasmCodeManager::Commit: Cannot make pre-reserved region writable Allocation failed - process out of memory
+ 1: 0x7f74d3c0633c node::Abort() [/lib/x86_64-linux-gnu/libnode.so.109]
+ 2: 0x7f74d3afa5db  [/lib/x86_64-linux-gnu/libnode.so.109]
+ 3: 0x7f74d3fec544 v8::Utils::ReportOOMFailure(v8::internal::Isolate*, char const*, bool) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 4: 0x7f74d3fec938 v8::internal::V8::FatalProcessOutOfMemory(v8::internal::Isolate*, char const*, bool) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 5: 0x7f74d48206b0 v8::internal::wasm::WasmCodeManager::Commit(v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 6: 0x7f74d4827751 v8::internal::wasm::WasmCodeAllocator::AllocateForCodeInRegion(v8::internal::wasm::NativeModule*, unsigned long, v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 7: 0x7f74d48287df v8::internal::wasm::NativeModule::CreateEmptyJumpTableInRegionLocked(int, v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 8: 0x7f74d4828e1f v8::internal::wasm::NativeModule::AddCodeSpaceLocked(v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 9: 0x7f74d48297dc v8::internal::wasm::NativeModule::NativeModule(v8::internal::wasm::WasmFeatures const&, v8::internal::wasm::DynamicTiering, v8::internal::VirtualMemory, std::shared_ptr<v8::internal::wasm::WasmModule const>, std::shared_ptr<v8::internal::Counters>, std::shared_ptr<v8::internal::wasm::NativeModule>*) [/lib/x86_64-linux-gnu/libnode.so.109]
+10: 0x7f74d4829d45 v8::internal::wasm::WasmCodeManager::NewNativeModule(v8::internal::Isolate*, v8::internal::wasm::WasmFeatures const&, unsigned long, std::shared_ptr<v8::internal::wasm::WasmModule const>) [/lib/x86_64-linux-gnu/libnode.so.109]
+11: 0x7f74d484032f v8::internal::wasm::WasmEngine::NewNativeModule(v8::internal::Isolate*, v8::internal::wasm::WasmFeatures const&, std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
+12: 0x7f74d47dd1fb v8::internal::wasm::AsyncCompileJob::CreateNativeModule(std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
+13: 0x7f74d47dd641 v8::internal::wasm::AsyncCompileJob::GetOrCreateNativeModule(std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
```

binCFI's messages:

```
      1 binCFI: denied: executable memory outside any module (CFI cannot check code there)
```

Files: `runs/f30a5a2/cover/node/wasm/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover f30a5a2 node/wasm`.

### `pyapp/load`: NONDET

Difference, original vs protected (first 40 lines of `runs/f30a5a2/cover/pyapp/load/diff`):

```
--- orig/stdout
+++ prot/stdout
@@ -4,7 +4,84 @@
 --- worker restart (HUP), then more load
 2 workers
 threads 160 160
-async 200 200 200
+Traceback (most recent call last):
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpx/_transports/default.py", line 101, in map_httpcore_exceptions
+    yield
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpx/_transports/default.py", line 394, in handle_async_request
+    resp = await self._pool.handle_async_request(req)
+           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/connection_pool.py", line 256, in handle_async_request
+    raise exc from None
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/connection_pool.py", line 236, in handle_async_request
+    response = await connection.handle_async_request(
+               ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/connection.py", line 103, in handle_async_request
+    return await self._connection.handle_async_request(request)
+           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/http11.py", line 136, in handle_async_request
+    raise exc
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/http11.py", line 106, in handle_async_request
+    ) = await self._receive_response_headers(**kwargs)
+        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/http11.py", line 177, in _receive_response_headers
+    event = await self._receive_event(timeout=timeout)
+            ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_async/http11.py", line 217, in _receive_event
+    data = await self._network_stream.read(
+           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_backends/anyio.py", line 32, in read
+    with map_exceptions(exc_map):
+  File "/usr/lib/python3.12/contextlib.py", line 158, in __exit__
+    self.gen.throw(value)
+  File "/home/runner/bincfi-eval/work/pyapp/venv/lib/python3.12/site-packages/httpcore/_exceptions.py", line 14, in map_exceptions
+    raise to_exc(exc) from exc
+httpcore.ReadError
+
```

Files: `runs/f30a5a2/cover/pyapp/load/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover f30a5a2 pyapp/load`.

## Flaky

New on this run but passed when re-run alone (timing in GUI scenarios, mostly): `squid/diskd`. Logs: `runs/f30a5a2/cover-isolate.*.log`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m45s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m24s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m31s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m33s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m08s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 1m58s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m27s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m14s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 0m58s |
| cloud | node | 8 | **PASS 7, JIT 1** | 20 (0) | 3m51s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m14s |
| cloud | pyapp | 3 | **PASS 2, NONDET 1** | 0 (0) | 1m34s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m46s |
| cloud | squid | 5 | PASS 5 | 38 (0) | 2m13s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 17m45s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m36s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m27s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/f30a5a2/cover/latest.tsv`; the suite comparison: `runs/f30a5a2/cover-cloud.diff`; prewarm log: `runs/f30a5a2/cover/cover.log`.
- One scenario: `runs/f30a5a2/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-f30a5a2/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test f30a5a2 cover-cloud` re-compares and `./bce func f30a5a2 --report-only` rewrites this report.
