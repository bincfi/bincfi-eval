# SPDX-License-Identifier: BSD-2-Clause
# lib/variant.sh -- source me. Turns BCV (a variant name) into the binCFI CLI, loader, store and the paths of
# every protected binary the suites, benchmarks and repros use.
#   BCV=orig        the original, unprotected binaries (same variable names; used for baselines)
#   BCV=snap|tip    the two builds evaluated on 2026-12-23 (legacy paths, see variants/*.conf)
#   BCV=<name>      any variant made with `bce add <name> <commit>` (layout under v/<name>/)
# Nothing here writes anything.
EV=$HOME/bincfi-eval; R=$EV/root; W=$EV/work
export EV R W
BCV=${BCV:-snap}
export BINCFI_UNINSTRUMENTED=${BINCFI_UNINSTRUMENTED:-deny}
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu

# Original binaries (Ubuntu 24.04 packages extracted with dpkg -x into $R; python is the system one).
ORIG_NGINX=$W/nginx/bin-orig/nginx            # dir also holds module symlinks + src/http/modules/perl
ORIG_PHP=$R/usr/bin/php8.3
ORIG_FPM=$R/usr/sbin/php-fpm8.3
ORIG_APACHE=$R/usr/sbin/apache2
ORIG_PG_BIN=$R/usr/lib/postgresql/16/bin
ORIG_MDB=$R/usr/sbin/mariadbd
ORIG_MDB_TEST=$R/usr/share/mysql/mysql-test
ORIG_MEMCACHED=$R/usr/bin/memcached
ORIG_REDIS=$R/usr/bin/redis-server
ORIG_REDIS_CLI=$R/usr/bin/redis-cli
ORIG_REDIS_BENCH=$R/usr/bin/redis-benchmark
ORIG_HAPROXY=$R/usr/sbin/haproxy
ORIG_VARNISH=$R/usr/sbin/varnishd
ORIG_NODE=$R/usr/bin/node
ORIG_RG=$R/usr/bin/rg
ORIG_FD=$R/usr/lib/cargo/bin/fd
ORIG_REDIS_TREE=$W/redis/tree-orig
ORIG_MEMC_TREE=$W/memcached/tree-orig

_conf=$EV/variants/$BCV.conf
if [ ! -f "$_conf" ]; then
  echo "bce: unknown variant '$BCV' (no $_conf). Known: $(ls $EV/variants | sed 's/\.conf$//' | tr '\n' ' ')" >&2
  return 2 2>/dev/null || exit 2
fi
REWRITE_FLAGS=; RUN_ENV=; C=; B=; LDR=; BINCFI_STORE=
source "$_conf"
[ -n "$RUN_ENV" ] && export $RUN_ENV

if [ "$BCV" = orig ]; then
  bcwrap() { "$@"; }            # run a program that is not rewritten on disk (python, java)
else
  export B LDR BINCFI_STORE
  # Defaults: the layout `bce build` produces under $C. A conf may override any of these (snap does).
  : ${NGINX_CFI:=$C/nginx/nginx} ${PHP_CFI:=$C/php.cfi} ${FPM_CFI:=$C/php-fpm.cfi} ${APACHE_CFI:=$C/apache2.cfi}
  : ${PG_CFI_BIN:=$C/pg/usr/lib/postgresql/16/bin} ${MDB_CFI:=$C/mariadbd.cfi} ${MDB_TEST:=$C/mdb/usr/share/mysql/mysql-test}
  : ${MEMCACHED_CFI:=$C/memcached.cfi} ${REDIS_CFI:=$C/redis-server.cfi} ${REDIS_CLI_CFI:=$C/redis-cli.cfi}
  : ${REDIS_BENCH_CFI:=$C/redis-benchmark.cfi} ${HAPROXY_CFI:=$C/haproxy.cfi} ${VARNISH_CFI:=$C/varnishd.cfi}
  : ${NODE_CFI:=$C/node.cfi} ${RG_CFI:=$C/rg.cfi} ${FD_CFI:=$C/fd.cfi}
  : ${REDIS_TREE:=$C/trees/redis} ${MEMC_TREE:=$C/trees/memcached}
  bcwrap() { "$B" run --loader "$LDR" --store "$BINCFI_STORE" "$@"; }
  bc_rewrite() { "$B" rewrite --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS "$@"; }
  bc_prewarm() { "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS "$@"; }
  bc_run()     { "$B" run --loader "$LDR" --store "$BINCFI_STORE" "$@"; }
fi
RUNS=$EV/runs/$BCV
unset _conf
