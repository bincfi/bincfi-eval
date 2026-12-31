# Cloud software coverage (the `cloud` group): binCFI [#52](https://github.com/bincfi/binCFI/pull/52) PostgreSQL's LLVM JIT

- merge commit: [`c7e4624`](https://github.com/bincfi/binCFI/commit/c7e46241f5274866b57674624f96db81e2876d19) (merged 2026-12-31T07:01:40Z)
- verdict: **cloud: NEW FAILURES 2**, 96 of 98 scenarios PASS
- CI run: https://github.com/bincfi/bincfi-eval/actions/runs/52980749985 (logs and raw results kept 90 days)

| group | verdict | PASS | scenarios | new | peak memory used | peak swap used |
|---|---|---|---|---|---|---|
| cloud | NEW FAILURES 2 | 96 | 98 | 2 | 14283 MB | 3929 MB |

# binCFI functionality report: fc7e462

| | |
|---|---|
| binCFI | `c7e4624 Merge pull request #52 from bincfi/postgres-llvm-jit (2026-12-30)` |
| variant | `fc7e462` (store `v/fc7e462/store`, loader `~/bce-fc7e462`) |
| scenarios | `bce test fc7e462 cover-cloud`: 98 scenarios of 17 programs, original vs protected (whole process, deny mode) |
| written | 2026-12-31T15:07:50+00:00 |
| machine | Intel(R) Xeon(R) 6975P-C; 7.0.0-1018-aws; glibc 2.39 |
| compared with | cover-cloud on fc7e462 (2026-12-31T15:07:50+00:00); baseline: baseline/cover-cloud.fails; known: expected/cover-cloud.known |
| wall time | cover 44m52s exit 0; total 44m52s finished 2026-12-31T15:07:50+00:00 |

## Verdict

**2 new failures** (failing under fc7e462, passing on the original binaries, not explained in `expected/cover.known`): `node/wasm`, `squid/connect_mgr`. Each is analysed below.

- Scenario verdicts: PASS 96, JIT 1, DIFF 1
- New: 2; flaky (new, but passed when re-run alone): 0; known: 0; known but now passing (fixed?): 0; failing only on the original: 0

## New failures

These need a person: a binCFI regression, a gap no one has met before, or a scenario that is flaky in a new way. The likely cause comes from code shape and is a hint, not a diagnosis.

### `node/wasm`: JIT

Difference, original vs protected (first 40 lines of `runs/fc7e462/cover/node/wasm/diff`):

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
 /tmp/bce-cover-fc7e462/w/work/wasm.js:3
 WebAssembly.instantiate(bytes).then(({ instance: { exports: e } }) => {
--- orig/stderr
+++ prot/stderr
@@ -0,0 +1,37 @@
+
+<--- Last few GCs --->
+
+[101338:0x5555602da220]       35 ms: Scavenge 2.2 (3.3) -> 1.7 (3.8) MB, 0.8 / 0.0 ms  (average mu = 1.000, current mu = 1.000) allocation failure; 
+[101338:0x5555602da220]       69 ms: Scavenge 2.9 (4.0) -> 2.6 (4.5) MB, 1.0 / 0.0 ms  (average mu = 1.000, current mu = 1.000) allocation failure; 
+
+
+<--- JS stacktrace --->
+
+FATAL ERROR: WasmCodeManager::Commit: Cannot make pre-reserved region writable Allocation failed - process out of memory
+ 1: 0x7f969180633c node::Abort() [/lib/x86_64-linux-gnu/libnode.so.109]
+ 2: 0x7f96916fa5db  [/lib/x86_64-linux-gnu/libnode.so.109]
+ 3: 0x7f9691bec544 v8::Utils::ReportOOMFailure(v8::internal::Isolate*, char const*, bool) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 4: 0x7f9691bec938 v8::internal::V8::FatalProcessOutOfMemory(v8::internal::Isolate*, char const*, bool) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 5: 0x7f96924206b0 v8::internal::wasm::WasmCodeManager::Commit(v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 6: 0x7f9692427751 v8::internal::wasm::WasmCodeAllocator::AllocateForCodeInRegion(v8::internal::wasm::NativeModule*, unsigned long, v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 7: 0x7f96924287df v8::internal::wasm::NativeModule::CreateEmptyJumpTableInRegionLocked(int, v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 8: 0x7f9692428e1f v8::internal::wasm::NativeModule::AddCodeSpaceLocked(v8::base::AddressRegion) [/lib/x86_64-linux-gnu/libnode.so.109]
+ 9: 0x7f96924297dc v8::internal::wasm::NativeModule::NativeModule(v8::internal::wasm::WasmFeatures const&, v8::internal::wasm::DynamicTiering, v8::internal::VirtualMemory, std::shared_ptr<v8::internal::wasm::WasmModule const>, std::shared_ptr<v8::internal::Counters>, std::shared_ptr<v8::internal::wasm::NativeModule>*) [/lib/x86_64-linux-gnu/libnode.so.109]
+10: 0x7f9692429d45 v8::internal::wasm::WasmCodeManager::NewNativeModule(v8::internal::Isolate*, v8::internal::wasm::WasmFeatures const&, unsigned long, std::shared_ptr<v8::internal::wasm::WasmModule const>) [/lib/x86_64-linux-gnu/libnode.so.109]
+11: 0x7f969244032f v8::internal::wasm::WasmEngine::NewNativeModule(v8::internal::Isolate*, v8::internal::wasm::WasmFeatures const&, std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
+12: 0x7f96923dd1fb v8::internal::wasm::AsyncCompileJob::CreateNativeModule(std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
+13: 0x7f96923dd641 v8::internal::wasm::AsyncCompileJob::GetOrCreateNativeModule(std::shared_ptr<v8::internal::wasm::WasmModule const>, unsigned long) [/lib/x86_64-linux-gnu/libnode.so.109]
```

binCFI's messages:

```
      1 binCFI: denied: executable memory outside any module (CFI cannot check code there)
```

Files: `runs/fc7e462/cover/node/wasm/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover fc7e462 node/wasm`.

### `squid/connect_mgr`: DIFF

Difference, original vs protected (first 40 lines of `runs/fc7e462/cover/squid/connect_mgr/diff`):

```
--- orig/stdout
+++ prot/stdout
@@ -22,7 +22,7 @@
 GET http://ORIGIN/big 200 TCP_HIT 3146060
 GET http://ORIGIN/big 200 TCP_MISS 3146051
 GET http://ORIGIN/plain.txt 200 TCP_MISS 262
-GET http://bce-proxy:PORT/squid-internal-mgr/info 200 TCP_MISS 2634
+GET http://bce-proxy:PORT/squid-internal-mgr/info 200 TCP_MISS 2635
 GET http://bce-proxy:PORT/squid-internal-mgr/menu 200 TCP_MISS 3814
 GET http://bce-proxy:PORT/squid-internal-mgr/objects 200 TCP_MISS 20359
 squid exit 134
```

Files: `runs/fc7e462/cover/squid/connect_mgr/` (orig/, prot/, diff, binCFI-lines). Re-run: `./bce cover fc7e462 squid/connect_mgr`.

## Per program

Modules: shared objects the original runs loaded (LD_DEBUG), dlopen'ed ones in brackets. Time: the program's last full run, both sides and prewarming.

| group | program | scenarios | verdicts | modules | time |
|---|---|---|---|---|---|
| light, cloud | ssh | 9 | PASS 9 | 0 (0) | 0m45s |
| cloud | apache | 4 | PASS 4 | 0 (0) | 3m26s |
| cloud | bind9 | 5 | PASS 5 | 37 (0) | 0m31s |
| cloud | haproxy | 5 | PASS 5 | 0 (0) | 0m32s |
| cloud | imagemagick | 7 | PASS 7 | 103 (23) | 1m11s |
| cloud | mariadb | 5 | PASS 5 | 14 (2) | 1m59s |
| cloud | memcached | 6 | PASS 6 | 0 (0) | 0m27s |
| cloud | mysql | 5 | PASS 5 | 15 (2) | 4m18s |
| cloud | nginx | 6 | PASS 6 | 7 (0) | 0m59s |
| cloud | node | 8 | **PASS 7, JIT 1** | 20 (0) | 3m55s |
| cloud | postgresql | 6 | PASS 6 | 30 (0) | 1m15s |
| cloud | pyapp | 3 | PASS 3 | 0 (0) | 1m28s |
| cloud | redis | 8 | PASS 8 | 17 (0) | 0m45s |
| cloud | squid | 5 | **PASS 4, DIFF 1** | 38 (0) | 2m01s |
| cloud | unbound | 4 | PASS 4 | 12 (0) | 18m43s |
| cloud | valkey | 8 | PASS 8 | 17 (0) | 1m37s |
| cloud | wordpress | 4 | PASS 4 | 0 (0) | 0m27s |

## Modules prewarming missed

`bincfi prewarm` of each program (with its manifests) did not predict these; the harness found them when the protected run was refused them (deny mode) and prewarmed them. A user would have to prewarm them by hand.

- `/bin/sh` (first needed by `postgresql/dump_restore`)
- `/usr/bin/stty` (first needed by `ssh/sshd_exec`)
- `/usr/bin/tty` (first needed by `ssh/sshd_exec`)

## Where to look

- Every verdict: `runs/fc7e462/cover/latest.tsv`; the suite comparison: `runs/fc7e462/cover-cloud.diff`; prewarm log: `runs/fc7e462/cover/cover.log`.
- One scenario: `runs/fc7e462/cover/<app>/<scenario>/` (diff, binCFI-lines, orig/ and prot/ outputs, triage.md); its work trees stay in `/tmp/bce-cover-fc7e462/res/` when it did not pass.
- Explaining a failure: add `<app>/<scenario><TAB>reason (case id)` to `expected/cover.known`; a site worth recognizing automatically goes in `expected/signatures.tsv`. Then `NORUN=1 ./bce test fc7e462 cover-cloud` re-compares and `./bce func fc7e462 --report-only` rewrites this report.
