# SPDX-License-Identifier: BSD-2-Clause
# cover/varnish.sh -- Varnish Cache 7.1 (Ubuntu's varnish) in front of the shared test server (CV_NEEDS http):
# VCL compiled to C (varnishd -C), then the real thing: varnishd compiles each VCL with the system cc into vgc.so
# and dlopen()s it in the manager and the cache child. That .so is native code made at run time, new each time, so no
# prewarm can have it (repros/C14-varnish-vcl-dlopen, binCFI #34): the app is prewarmed as any other (varnishd, its
# tools, the vmods, the compiler) and then runs in wait mode, where bincfid rewrites each vgc.so as it is loaded
# (CV_WAIT: checked in the service's log). Scenarios: caching (hits, misses, TTLs, grace,
# synthetic responses, vmods std/directors/cookie), bans and purges, varnishadm (vcl.load/use, param.set),
# varnishstat, varnishlog and varnishncsa over the shared log. varnishd, varnishadm and the log tools run protected.
CV_PROGS=(/usr/sbin/varnishd /usr/bin/varnishadm /usr/bin/varnishstat /usr/bin/varnishlog /usr/bin/varnishncsa)
CV_PREWARM=(/usr/bin/dash /usr/bin/x86_64-linux-gnu-gcc-13 /usr/libexec/gcc/x86_64-linux-gnu/13/cc1 /usr/libexec/gcc/x86_64-linux-gnu/13/collect2
            /usr/libexec/gcc/x86_64-linux-gnu/13/lto-wrapper /usr/libexec/gcc/x86_64-linux-gnu/13/lto1 /usr/bin/make /usr/bin/rm /usr/bin/mv /usr/bin/touch   # Ubuntu builds VCL with -flto
            /usr/bin/x86_64-linux-gnu-as /usr/bin/x86_64-linux-gnu-ld.bfd)
CV_PREWARM_EXCLUDE=('*LLVM*')   # binutils' plugin directory may hold LLVMgold.so (libLLVM: 18 GB to rewrite); never loaded here
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/varnish/vmods/*.so" "/usr/libexec/gcc/x86_64-linux-gnu/13/liblto_plugin.so")
CV_NOPREWARM=('*vgc.so')   # never prewarmed behind wait mode's back
CV_WAIT=('*vgc.so')
CV_JIT=("/usr/sbin/varnishd:pcre2" "/usr/bin/varnishlog:pcre2")   # their regexes (VCL, -q queries), as deployed
CV_NEEDS=(http)
CV_TIMEOUT=600

cv_setup() { :; }
VD=/usr/sbin/varnishd
vcl() {   # file -> a VCL whose backend is the shared server
  cat > "$1" <<EOF
vcl 4.1;
import std;
import directors;
import cookie;
backend origin { .host = "127.0.0.1"; .port = "$CV_HTTP_PORT"; }
acl purgers { "127.0.0.1"; }
sub vcl_init { new rr = directors.round_robin(); rr.add_backend(origin); }
sub vcl_recv {
  set req.backend_hint = rr.backend();
  if (req.method == "PURGE") { if (client.ip !~ purgers) { return (synth(405)); } return (purge); }
  if (req.url ~ "^/synth") { return (synth(418, "short and stout")); }
  if (req.url ~ "^/pass") { set req.url = regsub(req.url, "^/pass", ""); return (pass); }
  cookie.parse(req.http.Cookie); cookie.keep("keep"); set req.http.Cookie = cookie.get_string();
  if (req.http.Cookie == "") { unset req.http.Cookie; }
  set req.http.X-Norm = std.tolower(req.url);
}
sub vcl_backend_response { set beresp.ttl = 120s; set beresp.grace = 30s; set beresp.http.X-Backend = "origin"; }
sub vcl_deliver {
  set resp.http.X-Hits = obj.hits; if (obj.hits > 0) { set resp.http.X-Cache = "HIT"; } else { set resp.http.X-Cache = "MISS"; }
  unset resp.http.Age; unset resp.http.X-Varnish; unset resp.http.Date;
}
sub vcl_synth { set resp.http.Content-Type = "text/plain"; set resp.body = "" + resp.status + " " + resp.reason + {"
"}; return (deliver); }
EOF
}
start() { mkdir -p vw; vcl main.vcl
  xb $VD -F -n "$PWD/vw" -a "127.0.0.1:$CV_PORT" -T "127.0.0.1:$CV_PORT2" -f "$PWD/main.vcl" -s malloc,32m -p vcc_allow_inline_c=off > "$TMPDIR/varnishd.out"
  VP=$!; cv_wait_port "$CV_PORT" 150 || { echo "varnishd did not start"; tail -5 "$TMPDIR/varnishd.out" | grep -v '^$' | sed -E 's/vcl_[a-z]+\.[0-9.]+/vcl_X/'; return 1; }; }
stop() { cv_stop "$VP"; rm -rf vw main.vcl; }
c() { curl -sS -D - -o "$TMPDIR/b" "$@" | tr -d '\r' | grep -E '^(HTTP/|X-Cache:|X-Hits:|X-Backend:|Content-Length:|Content-Range:)'
      echo "body $(sha256sum < "$TMPDIR/b" | cut -c1-16)"; }
U="http://127.0.0.1:$CV_PORT"
adm() { x varnishadm -n "$PWD/vw" "$@"; }

sc_vcl_compile() {   # the VCL compiler alone: C source out, nothing loaded
  vcl main.vcl; x $VD -C -f "$PWD/main.vcl" -n "$PWD/vw" 2>&1 | grep -cE '^(static|const|void|int|VGC_)'; echo "rc $?"
  printf 'vcl 4.1;\nbackend b { .host = "127.0.0.1"; }\nsub vcl_recv { set req.nonsense = 1; }\n' > bad.vcl
  x $VD -C -f "$PWD/bad.vcl" -n "$PWD/vw" 2>&1 | grep -E "Unknown variable|Symbol not found|req.nonsense|Running VCC-compiler failed" | sort -u
  rm -rf vw main.vcl bad.vcl; }
sc_cache() {
  start || return; local i
  c "$U/page2.html"; c "$U/page2.html"; c "$U/dir/file1.txt"; c "$U/dir/file1.txt"; c -H 'Cookie: keep=1; drop=2' "$U/cookie/show"
  c "$U/synth/x"; c "$U/pass/page2.html"; c -r 0-99 "$U/big"; c -r 0-99 "$U/big"; c --compressed "$U/gzip"; c "$U/status/404"
  for i in $(seq 1 30); do curl -s -o /dev/null "$U/dir/file$((i % 10)).txt"; done; c "$U/dir/file3.txt"
  c -X PURGE "$U/page2.html"; c "$U/page2.html"; c "$U/page2.html"
  stop; }
sc_admin() {
  start || return; c "$U/page2.html" > /dev/null; c "$U/json" > /dev/null; c "$U/json" > /dev/null
  adm ping | cut -c1-4; adm status; adm vcl.list | awk '{print $1, $2}'
  vcl second.vcl; sed -i 's/set beresp.ttl = 120s;/set beresp.ttl = 5s; set beresp.http.X-Second = "yes";/' second.vcl
  adm vcl.load second "$PWD/second.vcl" | head -1; adm vcl.use second | head -1; c "$U/plain.txt"; adm vcl.list | awk '{print $1, $2, $NF}'
  adm param.show default_ttl | head -2 | sed 's/ *$//'; adm param.set default_ttl 60; adm param.show default_ttl | sed -n 2p | sed 's/ *$//'
  adm ban req.url '~' '^/json'; adm ban.list | grep -oE 'req\.url ~ .*'; c "$U/json"
  adm vcl.discard boot 2>&1 | head -1; adm backend.list | awk 'NR > 1 {print $1, $2}'
  step varnishstat; x varnishstat -n "$PWD/vw" -1 -f 'MAIN.client_req' -f 'MAIN.cache_hit' -f 'MAIN.cache_miss' -f 'MAIN.bans' | awk '{print $1}'
  x varnishstat -n "$PWD/vw" -j -f MAIN.uptime | grep -c '"MAIN.uptime"'
  step "the shared log"; x varnishlog -n "$PWD/vw" -d -g request -q 'ReqURL ~ "json"' -i ReqURL -i RespStatus | awk '$2 ~ /Req|Resp/ {print $2, $3}' | sort | uniq -c
  x varnishncsa -n "$PWD/vw" -d -F '%m %U %s %{Varnish:hitmiss}x' | sort | uniq -c
  rm -f second.vcl; stop; }
