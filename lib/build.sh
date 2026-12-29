# SPDX-License-Identifier: BSD-2-Clause
# lib/build.sh -- sourced by `bce build`. Builds the protected binaries of variant $BCV (lib/variant.sh loaded).
# Idempotent: an output that exists is kept (FORCE=1 rebuilds). The store is filled with every module the
# binaries load (rewrite --prewarm, plus explicit prewarms for plugins loaded with dlopen).
# Full command output goes to $C/build.log; the console gets one line per step.
BUILDLOG=$C/build.log
short() { echo "${1/#$EV\//}"; }
need() { [ -n "$FORCE" ] || [ ! -e "$1" ]; }
_do() {  # run a bincfi command, log it, print time/peak and any failure or warning lines (no -q: it hides
         # warnings such as "N stack switches binCFI does not follow", which predict a violation at run time)
  local t; t=$(mktemp); echo "### $*" >> "$BUILDLOG"
  /usr/bin/time -f "%e s, peak %M KB" "$@" > "$t" 2>&1; local rc=$?
  cat "$t" >> "$BUILDLOG"
  printf '    %s  rc=%s\n' "$(tail -1 "$t")" "$rc"
  grep -E "^ *failed |FAILED|[Ee]rror:|Traceback|WARNING" "$t" | grep -v "^###" | head -8 | sed 's/^/    ! /'
  rm -f "$t"; return $rc
}
rw()  { local s=$1 d=$2; shift 2; need "$d" || { echo "  have    $(short "$d")"; return 0; }
        mkdir -p "$(dirname "$d")"; echo "  rewrite $(short "$s") -> $(short "$d")"
        _do "$B" rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS "$s" -o "$d" --prewarm "$@"; }
rw0() { local s=$1 d=$2; shift 2; need "$d" || return 0; mkdir -p "$(dirname "$d")"
        _do "$B" rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS "$s" -o "$d" "$@" > /dev/null; }
pw()  { echo "  prewarm $(echo "$*" | sed "s#$EV/##g" | cut -c1-110)"
        _do "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS "$@"; }

b_nginx() {
  rw "$R/usr/sbin/nginx" "$NGINX_CFI"; local d; d=$(dirname "$NGINX_CFI")
  for m in "$R"/usr/lib/nginx/modules/*.so; do ln -sf "$m" "$d/"; done      # nginx-tests load modules from here
  mkdir -p "$d/src/http/modules"; ln -sfn "$R/usr/lib/x86_64-linux-gnu/perl5/5.38" "$d/src/http/modules/perl"
  pw "$R"/usr/lib/nginx/modules/*.so; pw /usr/bin/perl --manifest perl
  pw $(find "$R" -path '*auto/nginx/*.so')      # perl XS part of ngx_http_perl_module (dlopened by perl inside nginx)
}
b_php() {
  ls "$R"/usr/lib/php/20230831/*.so > "$C/php-ext.manifest"
  rw "$ORIG_PHP" "$PHP_CFI"; pw --manifest gconv --manifest "$C/php-ext.manifest" "$ORIG_PHP"
  rw "$ORIG_FPM" "$FPM_CFI"; pw --manifest gconv --manifest "$C/php-ext.manifest" "$ORIG_FPM"
}
b_apache() { rw "$ORIG_APACHE" "$APACHE_CFI"; pw "$R"/usr/lib/apache2/modules/*.so; }
b_pg() {
  local P; P=$(dirname "$PG_CFI_BIN"); local U=${P%/lib/postgresql/16}
  mkdir -p "$PG_CFI_BIN" "$U/share"
  [ -e "$P/lib" ] || ln -sfn "$R/usr/lib/postgresql/16/lib" "$P/lib"
  [ -e "$U/share/postgresql" ] || ln -sfn "$R/usr/share/postgresql" "$U/share/postgresql"
  echo "  rewrite postgresql bin/* -> $(short "$PG_CFI_BIN")"
  for f in "$ORIG_PG_BIN"/*; do rw0 "$f" "$PG_CFI_BIN/$(basename "$f")"; done
  ls "$R"/usr/lib/postgresql/16/lib/*.so | grep -v llvmjit > "$C/pg.manifest"   # libLLVM JIT: known gap (C02)
  pw --manifest "$C/pg.manifest" "$ORIG_PG_BIN"/*   # originals: prewarm also rewrites the programs it is given into the store
  pw "$W"/pg/postgresql-16.16/src/test/regress/*.so /usr/bin/dash /usr/bin/bash
}
b_mariadb() {
  rw "$ORIG_MDB" "$MDB_CFI"; pw "$R"/usr/lib/mysql/plugin/*.so
  local Q=${MDB_TEST%/share/mysql/mysql-test}       # .../usr of a tree whose sbin/mariadbd is the protected one
  if [ ! -d "$MDB_TEST" ]; then
    echo "  mysql-test tree -> $(short "$MDB_TEST") (real copy: tests write into it)"
    mkdir -p "$Q/sbin" "$Q/share/mysql"
    for d in bin lib libexec; do ln -sfn "$R/usr/$d" "$Q/$d"; done
    for d in "$R"/usr/share/*; do [ "$(basename "$d")" = mysql ] || ln -sfn "$d" "$Q/share/"; done
    for d in "$R"/usr/share/mysql/*; do [ "$(basename "$d")" = mysql-test ] || ln -sfn "$d" "$Q/share/mysql/"; done
    cp -r "$ORIG_MDB_TEST" "$MDB_TEST"
  fi
  [ -L "$Q/sbin/mariadbd" ] || [ ! -e "$Q/sbin/mariadbd" ] && ln -sfn "$MDB_CFI" "$Q/sbin/mariadbd"
}
b_memcached() {
  rw "$ORIG_MEMCACHED" "$MEMCACHED_CFI"
  [ -d "$MEMC_TREE" ] || { mkdir -p "$(dirname "$MEMC_TREE")"; cp -r "$ORIG_MEMC_TREE" "$MEMC_TREE"; }  # has the relaxed_privileges patch
  ln -sf "$MEMCACHED_CFI" "$MEMC_TREE/memcached"; ln -sf "$MEMCACHED_CFI" "$MEMC_TREE/memcached-debug"
}
b_redis() {
  rw "$ORIG_REDIS" "$REDIS_CFI"; rw "$ORIG_REDIS_CLI" "$REDIS_CLI_CFI"; rw "$ORIG_REDIS_BENCH" "$REDIS_BENCH_CFI"
  [ -d "$REDIS_TREE" ] || { mkdir -p "$(dirname "$REDIS_TREE")"; cp -r "$W/redis/redis-7.0.15" "$REDIS_TREE"; }
  for n in redis-server redis-check-aof redis-check-rdb; do ln -sf "$REDIS_CFI" "$REDIS_TREE/src/$n"; done
  ln -sf "$REDIS_CLI_CFI" "$REDIS_TREE/src/redis-cli"; ln -sf "$REDIS_BENCH_CFI" "$REDIS_TREE/src/redis-benchmark"
}
b_haproxy() { rw "$ORIG_HAPROXY" "$HAPROXY_CFI"; }
b_varnish() {
  ls "$R"/usr/lib/x86_64-linux-gnu/varnish/vmods/*.so > "$C/vmods.manifest"
  rw "$ORIG_VARNISH" "$VARNISH_CFI"; pw --manifest "$C/vmods.manifest" "$ORIG_VARNISH"
}
b_python() { pw --manifest python3 --manifest "$W/py/venv.manifest" /usr/bin/python3.12; }  # numpy fails: C15
b_rust() { rw "$ORIG_RG" "$RG_CFI"; rw "$ORIG_FD" "$FD_CFI"; }
b_node() { rw "$ORIG_NODE" "$NODE_CFI"; }
b_java() { local J=$R/usr/lib/jvm/java-21-openjdk-amd64; find "$J/lib" -name '*.so' > "$C/jdk.manifest"
           pw --manifest "$C/jdk.manifest" "$J/bin/java"; }

BUILD_LIGHT="nginx php apache pg mariadb memcached redis haproxy varnish python rust"
BUILD_HEAVY="node java"
build_variant() {   # [components... | light | heavy | all]
  [ "$BCV" = orig ] && { echo "nothing to build for orig"; return 0; }
  mkdir -p "$C" "$BINCFI_STORE"
  local list="$*"; [ -z "$list" ] && list=light
  list=${list//light/$BUILD_LIGHT}; list=${list//heavy/$BUILD_HEAVY}; list=${list//all/$BUILD_LIGHT $BUILD_HEAVY}
  echo "== build $BCV: $list   (log: $(short "$BUILDLOG"))"
  local s0=$SECONDS
  for c in $list; do
    declare -F "b_$c" > /dev/null || { echo "unknown component $c (have: $BUILD_LIGHT $BUILD_HEAVY)"; return 2; }
    echo "[$c]"; local s=$SECONDS; "b_$c"; echo "  ($((SECONDS - s)) s)"
  done
  echo "== build $BCV done in $((SECONDS - s0)) s; store $(du -sh "$BINCFI_STORE" | cut -f1)"
}
