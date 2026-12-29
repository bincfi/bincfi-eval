# SPDX-License-Identifier: BSD-2-Clause
# lib/suites.sh -- sourced by `bce test` / `bce perf` after lib/variant.sh. One run_<suite> per suite (writes the
# raw log to $L), one parse_<suite> <log> (prints the sorted failure set, one item per line, comparable with
# baseline/<suite>.fails), one totals_<suite> <log> (one short line). Suites for the same variant must not run
# concurrently (shared ports, the PHP test tree); different suites may.
SUITES_QUICK="nginx memcached haproxy apache pyapp rust"
SUITES_ALL="nginx memcached haproxy apache pyapp rust redis pg php cpython mariadb cover"
# durations under protection, measured on m5d 2026-12-24 (20 cores): nginx 1m, memcached 1m, haproxy 1m, apache/pyapp/rust
# <10s each, redis 7m, pg 2m, php 5m, cpython 3m, mariadb 20m (main 2m + 22 extended suites).
nocolor() { sed 's/\x1b\[[0-9;]*m//g' "$@"; }
wait_http() { for _ in $(seq 1 ${2:-40}); do curl -s -o /dev/null -m 2 "$1" && return 0; sleep 0.5; done; return 1; }

# ---------- servers shared by functional suites and benchmarks ----------
apache_start() {  # tag http https httpd-bin fpm-bin : Apache event MPM + PHP-FPM, TLS, h2, proxy, cache (conf from work/apache/conf)
  local tag=$1 P=$2 S=$3 HT=$4 FPM=$5 D=$EV/runs/$1/apache
  rm -rf "$D"; mkdir -p "$D/run" "$D/logs"
  sed -E "s#@EV@#$EV#g; s#$W/apache/run/cfi#$D/run#g; s#$W/apache/logs/cfi#$D/logs#g; s#28081#$P#g; s#28444#$S#g" "$W/apache/conf/httpd-cfi.conf" > "$D/httpd.conf"
  sed -E "s#@EV@#$EV#g; s#$W/apache/run/cfi#$D/run#g; s#$W/apache/logs/cfi#$D/logs#g" "$W/apache/conf/fpm-cfi.conf" > "$D/fpm.conf"
  sed "s#@EV@#$EV#g" "$W/apache/conf/php.ini" > "$D/php.ini"   # the confs hold @EV@ for the eval root
  setsid nohup "$FPM" -n -c "$D/php.ini" -y "$D/fpm.conf" > "$D/logs/fpm.out" 2>&1 < /dev/null & echo $! > "$D/fpm.pgid"
  sleep 1; "$HT" -f "$D/httpd.conf" -k start
  wait_http "http://127.0.0.1:$P/small.txt" || { echo "apache $tag did not come up"; tail -3 "$D/logs/error.log" "$D/logs/fpm.out"; return 1; }
}
apache_stop() { local D=$EV/runs/$1/apache
  [ -f "$D/run/httpd.pid" ] && kill "$(cat "$D/run/httpd.pid")" 2>/dev/null
  [ -f "$D/fpm.pgid" ] && kill -TERM -- "-$(cat "$D/fpm.pgid")" 2>/dev/null; sleep 1; }
pyapp_start() {   # tag port python-command... : FastAPI app (work/py/app.py), uvicorn 2 workers, uvloop + httptools
  local tag=$1 port=$2; shift 2; mkdir -p "$EV/runs/$tag"
  # only the setsid command goes in the background, so $! is uvicorn itself (its own process group); with
  # "cd && unset && setsid ... &" $! was a bash subshell, pyapp_stop missed, and uvicorn outlived the run.
  ( cd "$W/py" || exit 1; unset LD_LIBRARY_PATH
    setsid nohup "$@" -m uvicorn app:app --host 127.0.0.1 --port "$port" --workers 2 \
      --loop uvloop --http httptools > "$EV/runs/$tag/uvicorn.log" 2>&1 < /dev/null & echo $! > "$EV/runs/$tag/uvicorn.pgid" )
  wait_http "http://127.0.0.1:$port/ping" 60 || { echo "uvicorn $tag did not come up"; tail -5 "$EV/runs/$tag/uvicorn.log"; return 1; }
}
pyapp_stop() { local f=$EV/runs/$1/uvicorn.pgid; [ -f "$f" ] && kill -TERM -- "-$(cat "$f")" 2>/dev/null; sleep 1; }
pyapp_cmd() {     # prints nothing; sets PYAPP=(...) for the current variant
  if [ "$BCV" = orig ]; then PYAPP=("$W/py/venv/bin/python"); else PYAPP=("$B" run --loader "$LDR" --store "$BINCFI_STORE" "$W/py/venv/bin/python"); fi; }
pg_start() {      # tag port bindir : fresh cluster in /tmp/bce-pg-<tag> (jit=off; the JIT case is repro C02)
  local tag=$1 port=$2 BIN=$3 D=/tmp/bce-pg-$1
  rm -rf "$D" "$D.sock"; mkdir -p "$D.sock"
  "$BIN/initdb" -D "$D" --no-locale -E UTF8 -U postgres > "$D.initdb.log" 2>&1 || { echo "initdb failed ($tag)"; tail -3 "$D.initdb.log"; return 1; }
  printf "port = %s\nunix_socket_directories = '%s'\nlisten_addresses = ''\nmax_connections = 200\nshared_buffers = 512MB\nmax_prepared_transactions = 20\nmax_worker_processes = 16\nmax_parallel_workers_per_gather = 4\njit = off\n" "$port" "$D.sock" >> "$D/postgresql.conf"
  "$BIN/pg_ctl" -D "$D" -l "$D.log" -w start > /dev/null || { echo "pg start failed ($tag)"; tail -3 "$D.log"; return 1; }
}
pg_stop() { "$3/pg_ctl" -D "/tmp/bce-pg-$1" -m fast -w stop > /dev/null 2>&1; }

# ---------- functional suites ----------
bins_nginx() { echo "$NGINX_CFI"; }
run_nginx() {     # official nginx-tests (rev a551a29, matches 1.24), 453 files / 5115 subtests
  ( export PERL5LIB=$R/usr/share/perl5:$R/usr/lib/x86_64-linux-gnu/perl5/5.38 TEST_NGINX_BINARY=$NGINX_CFI
    cd "$W/nginx/nginx-tests" && prove -j 10 --timer . ) > "$L" 2>&1; echo "exit $?" >> "$L"; }
parse_nginx()  { awk '/^Test Summary Report/{s=1} s && /^\.\//{print $1}' "$1" | sort -u; }
totals_nginx() { grep -oE "^Files=[0-9]+, Tests=[0-9]+" "$1"; }

bins_memcached() { echo "$MEMCACHED_CFI $MEMC_TREE"; }
run_memcached() { ( cd "$MEMC_TREE" && prove -j 8 t/ ) > "$L" 2>&1; echo "exit $?" >> "$L"; }   # official t/, 95 files
parse_memcached()  { awk '/^Test Summary Report/{s=1} s && /^t\//{print $1}' "$1" | sort -u; }
totals_memcached() { grep -oE "^Files=[0-9]+, Tests=[0-9]+" "$1"; }

bins_haproxy() { echo "$HAPROXY_CFI"; }
run_haproxy() {   # official reg-tests through VTest, 203 tests
  ( export HAPROXY_PROGRAM=$HAPROXY_CFI VTEST_PROGRAM=$W/haproxy/VTest/vtest TMPDIR=/tmp/bh-$BCV   # short on purpose: deepest haproxy socket path = TMPDIR + ~90 bytes, limit 107
    rm -rf "$TMPDIR"; mkdir -p "$TMPDIR"; cd "$W/haproxy/haproxy-2.8.30" && sh scripts/run-regtests.sh --j 8 --keep-logs reg-tests ) > "$L" 2>&1
  echo "exit $?" >> "$L"; hap_reap "$BCV"; }
# VTest leaves the remaining haproxy instances of a test running when the test fails early (e.g. websocket.vtc,
# which fails with the original too): stop those whose config is under this run's TMPDIR.
hap_reap() { pkill -TERM -f -- "/tmp/bh-$1/haregtests" 2>/dev/null; return 0; }
parse_haproxy()  { grep -oE "TEST reg-tests/[^ ]+ FAILED" "$1" | awk '{print $2}' | sort -u; }
totals_haproxy() { echo "failed=$(parse_haproxy "$1" | wc -l)"; }
isolate_haproxy() {  # test file -> 0 if it passes when run alone
  ( export HAPROXY_PROGRAM=$HAPROXY_CFI VTEST_PROGRAM=$W/haproxy/VTest/vtest TMPDIR=/tmp/bh-$BCV-i
    rm -rf "$TMPDIR"; mkdir -p "$TMPDIR"; cd "$W/haproxy/haproxy-2.8.30" && sh scripts/run-regtests.sh --j 1 "$1" ) > "$RUNS/haproxy.isolate.$(basename "$1").log" 2>&1
  hap_reap "$BCV-i"
  ! grep -q "TEST .* FAILED" "$RUNS/haproxy.isolate.$(basename "$1").log" && grep -q "passed" "$RUNS/haproxy.isolate.$(basename "$1").log"; }

bins_redis() { echo "$REDIS_CFI $REDIS_CLI_CFI $REDIS_BENCH_CFI $REDIS_TREE"; }
run_redis() {     # official runtest (redis 7.0.15 tree, binaries symlinked into src/)
  mkdir -p "$W/redis/bin"; ln -sf "$R/usr/bin/tclsh8.6" "$W/redis/bin/tclsh8.6"
  # corrupt-dump-fuzzer is skipped: when a random payload makes redis-server exit (expected), the test calls
  # restart_server, and start_server later closes the already-closed client -> [exception] that aborts the whole
  # runtest (redis 7.0.15 test-framework bug; reproduces with the original binary).
  ( export TCL_LIBRARY=$R/usr/share/tcltk/tcl8.6 PATH=$W/redis/bin:$PATH; cd "$REDIS_TREE" && ./runtest --clients 16 --timeout 1200 \
      --skipunit integration/corrupt-dump-fuzzer ) > "$L" 2>&1
  echo "exit $?" >> "$L"; }
parse_redis()  { nocolor "$1" | grep -E '^\[(err|exception|timeout)\]' | sort -u; }
totals_redis() { echo "ok=$(nocolor "$1" | grep -c '^\[ok\]')"; }

bins_pg() { echo "$PG_CFI_BIN/postgres"; }
run_pg() {        # regression (parallel_schedule), isolation, 31 contrib modules (installcheck); fresh cluster
  local O=$RUNS/pg S=$W/pg/postgresql-16.16 P=55460 SOCK=/tmp/bce-pg-$BCV.sock BIN=$PG_CFI_BIN
  rm -rf "$O"; mkdir -p "$O/contrib"
  { pg_start "$BCV" $P "$BIN" || return 1
    ( cd "$S/src/test/regress" && ./pg_regress --inputdir=. --outputdir="$O/regress" --bindir="$BIN" --dlpath=. --max-concurrent-tests=20 \
        --host="$SOCK" --port=$P --user=postgres --schedule=parallel_schedule ) > "$O/regress.txt" 2>&1
    ( cd "$S/src/test/isolation" && ./pg_isolation_regress --inputdir=. --outputdir="$O/iso" --bindir="$BIN" \
        --host="$SOCK" --port=$P --user=postgres --schedule=isolation_schedule ) > "$O/iso.txt" 2>&1
    local C=$S/contrib PR=$S/src/test/regress/pg_regress
    for m in hstore pgcrypto pg_trgm ltree cube earthdistance citext btree_gist btree_gin intarray tablefunc fuzzystrmatch unaccent \
             pageinspect amcheck bloom seg isn lo pgstattuple pg_buffercache dict_int dict_xsyn tsm_system_rows tsm_system_time uuid-ossp \
             postgres_fdw dblink pg_visibility pgrowlocks xml2 tcn sslinfo file_fdw; do
      [ -d "$C/$m" ] || continue; grep -q '^NO_INSTALLCHECK' "$C/$m/Makefile" && continue
      local T OPTS; T=$(make -s -C "$C/$m" -f Makefile -f - print-regress <<<'print-regress: ; @echo $(REGRESS)' 2>/dev/null); [ -z "$T" ] && continue
      OPTS=$(make -s -C "$C/$m" -f Makefile -f - print-opts <<<'print-opts: ; @echo $(REGRESS_OPTS)' 2>/dev/null)
      ( cd "$C/$m" && $PR --inputdir="$C/$m" --outputdir="$O/contrib/$m" --bindir="$BIN" --host="$SOCK" --port=$P --user=postgres \
          --dbname=contrib_regression $OPTS $T ) > "$O/contrib/$m.txt" 2>&1
    done
    pg_stop "$BCV" $P "$BIN"
    tail -n 3 "$O/regress.txt" "$O/iso.txt"; grep -c "^ok" "$O"/contrib/*.txt | sed "s#$O/contrib/##"
  } > "$L" 2>&1; }
parse_pg() {      # arg: the log; reads the per-part files next to it
  local O; O=$(dirname "$1")/pg
  { sed -nE 's/^not ok +[0-9]+ +[-+] +([^ ]+).*/regress:\1/p' "$O/regress.txt"
    sed -nE 's/^not ok +[0-9]+ +[-+] +([^ ]+).*/iso:\1/p' "$O/iso.txt"
    for f in "$O"/contrib/*.txt; do sed -nE "s/^not ok +[0-9]+ +[-+] +([^ ]+).*/contrib\/$(basename "$f" .txt):\1/p" "$f"; done; } | sort -u; }
totals_pg() { local O; O=$(dirname "$1")/pg; echo "ok=$(cat "$O/regress.txt" "$O/iso.txt" "$O"/contrib/*.txt 2>/dev/null | grep -c '^ok')"; }

bins_php() { echo "$PHP_CFI"; }
# the 23 directories of the baseline run (12553 tests); the whole tree has 18693 and the baseline knows nothing of the rest
PHP_DIRS="Zend ext/standard ext/pcre ext/date ext/json ext/spl ext/hash ext/random ext/reflection ext/ctype ext/iconv ext/posix ext/sockets ext/opcache ext/zlib ext/openssl ext/filter ext/session ext/tokenizer ext/calendar ext/phar ext/pdo sapi/cli"
run_php() {       # php-src 8.3.6 run-tests.php over PHP_DIRS, 16 extensions + opcache (tests write into the tree)
  local E=$R/usr/lib/php/20230831 X=$PHP_CFI
  ( export TEST_PHP_EXECUTABLE=$X NO_INTERACTION=1 REPORT_EXIT_STATUS=1 SKIP_ONLINE_TESTS=1 SKIP_SLOW_TESTS=1
    cd "$W/php/php-8.3.6" && "$ORIG_PHP" -n run-tests.php -n -p "$X" -j16 -q --no-progress -d extension_dir=$E \
      $(for e in ctype iconv posix tokenizer sockets calendar exif fileinfo ftp gettext pdo phar shmop sysvmsg sysvsem sysvshm; do echo -d extension=$e; done) \
      -d zend_extension=opcache $PHP_DIRS ) > "$L" 2>&1; echo "exit $?" >> "$L"; }
parse_php()  { nocolor "$1" | sed -nE 's/^FAIL .*\[([^]]+)\][[:space:]]*$/\1/p' | sort -u; }
totals_php() { grep -E "^Tests (passed|failed) " "$1" | awk '{printf "%s=%s ", $2, $4}'; }

bins_cpython() { echo /usr/bin/python3.12; }
run_cpython() {   # CPython 3.12 regrtest (Ubuntu libpython3.12-testsuite in ./pyt), minus 5 tests that hang here unprotected too
  local T=/tmp/bce-cpyt-$BCV; rm -rf "$T"; mkdir -p "$T"
  ( cd "$T" && unset LD_LIBRARY_PATH && export PYTHONPATH=$EV/pyt && bcwrap /usr/bin/python3.12 -m test -j8 --timeout 600 \
      -x test_threading test_interpreters test_repl test_exceptions test__xxsubinterpreters ) > "$L" 2>&1; echo "exit $?" >> "$L"; }
parse_cpython() { awk '/Re-running|== Tests result/{exit} {print}' "$1" | grep -oE "\] test[^ ]* (failed|crashed|timed out)" | awk '{print $2}' | sort -u; }
totals_cpython() { grep -E "^Total tests:|^Result:|== Tests result" "$1" | tail -2 | tr '\n' ' '; }
isolate_cpython() {  # test-name -> 0 if it passes when run alone (load flake)
  ( cd "/tmp/bce-cpyt-$BCV" 2>/dev/null || cd /tmp; unset LD_LIBRARY_PATH; export PYTHONPATH=$EV/pyt
    timeout 1200 bcwrap /usr/bin/python3.12 -m test --timeout 900 "$1" ) > "$RUNS/cpython.isolate.$1.log" 2>&1
  grep -qE "Tests? result: SUCCESS|^Result: SUCCESS" "$RUNS/cpython.isolate.$1.log"; }

bins_mariadb() { echo "$MDB_CFI $MDB_TEST"; }
MDB_SUITES=main,innodb,rpl,binlog,perfschema,parts,versioning,json,gcol,vcol,encryption,sql_sequence,plugins,period,maria,roles,handler,heap,funcs_1,multi_source,atomic,innodb_fts,innodb_gis
run_mariadb() {   # mariadb-test-run: main + 22 extended suites (~4000 tests)
  local V=/tmp/bce-mtr-$BCV; rm -rf "$V"
  ( cd "$MDB_TEST" && perl ./mariadb-test-run.pl --vardir="$V" --force --max-test-fail=0 --retry=0 --parallel=10 --suite=${MDB_SUITE_LIST:-$MDB_SUITES} ) > "$L" 2>&1
  echo "exit $?" >> "$L"; }
parse_mariadb() {   # fail items keep the combination; skip items do not (combination labels of skipped tests vary between runs)
  { grep -E "\[ fail \]" "$1" | sed -E "s/^([^ ]+( '[^']*')?).*/fail \\1/"; grep -E "\[ skipped \]" "$1" | awk '{print "skip", $1}'; } | sort -u; }
totals_mariadb() { echo "pass=$(grep -c '\[ pass \]' "$1") fail=$(grep -c '\[ fail \]' "$1") skip=$(grep -c '\[ skipped \]' "$1")"; }

bins_apache() { echo "$APACHE_CFI $FPM_CFI"; }
run_apache() {    # 26 content/protocol checks (static, gzip, rewrite, PHP-FPM, proxy, TLS, h2, h2c, range, status)
  apache_start "$BCV" 28091 28454 "$APACHE_CFI" "$FPM_CFI" > "$L.start" 2>&1 || { cat "$L.start" > "$L"; return 1; }
  bash "$W/apache/func.sh" 28091 28454 > "$L" 2>&1; apache_stop "$BCV"; }
parse_apache()  { sed -E "s/^(status +[0-9]+) [0-9]+/\1 N/" "$1" | sort -u; }   # exact match vs the original (status page size varies)
totals_apache() { echo "checks=$(wc -l < "$1")"; }

bins_pyapp() { echo /usr/bin/python3.12; }
run_pyapp() {     # FastAPI/pydantic-core/orjson/cryptography/uvloop/httptools service + httpx client (work/py)
  pyapp_cmd; pyapp_start "$BCV" 27091 "${PYAPP[@]}" > "$L" 2>&1 || return 1
  ( unset LD_LIBRARY_PATH; "$W/py/venv/bin/python" "$W/py/client.py" http://127.0.0.1:27091 ) > "$L" 2>&1; pyapp_stop "$BCV"; }
parse_pyapp()  { cat "$1"; }               # one JSON line; exact match against the original's
totals_pyapp() { echo "bytes=$(wc -c < "$1")"; }

bins_rust() { echo "$RG_CFI $FD_CFI"; }
run_rust() { BCV=$BCV bash "$W/rust/test.sh" > "$L" 2>&1; }   # ripgrep 14.1 + fd 9.0, 14 checks vs the originals
parse_rust()  { grep '^DIFF' "$1" | sed -E 's/ \(exit.*//' | sort -u; }
totals_rust() { echo "same=$(grep -c '^same' "$1") $(grep -E '^(orig|cfi) best' "$1" | tr '\n' ' ')"; }

# ---------- coverage scenarios (bce cover, lib/cover.sh) as suites ----------
# cover = every app (bce cover's light, heavy, paper and cloud groups); cover-light, cover-heavy, cover-paper, cover-cloud = one group.
# A failure item is a scenario (app/scenario) whose verdict in this run is not PASS or SKIP. The original's items are
# scenario noise (NONDET, BROKEN), adopted as the baseline; expected/cover-*.known are links to expected/cover.known,
# the file `bce cover` marks [known] from. A new item is re-run alone once (isolate: GUI timing): FLAKY if it passes.
# The scenarios' own results stay where `bce cover` keeps them (runs/<v>/cover/: latest.tsv, <app>/<scenario>/diff).
cover_suite() {   # group: the group's scenarios through cover_main; this run's verdicts are appended to $L
  local T=$RUNS/cover/results.tsv n0=0 rc; [ -f "$T" ] && n0=$(wc -l < "$T")
  ( source "$EV/lib/cover.sh"; cover_main "$1" ) > "$L" 2>&1; rc=$?
  { echo "exit $rc"; echo "## verdicts of this run (lines of runs/$BCV/cover/results.tsv)"; [ -f "$T" ] && tail -n +$((n0 + 1)) "$T"; } >> "$L"; }
cover_parse()  { awk -F'\t' '/^## verdicts/ {v = 1; next} v && NF > 2 && $3 != "PASS" && $3 != "SKIP" {print $2}' "$1" | sort -u; }
cover_totals() { awk -F'\t' '/^## verdicts/ {v = 1; next} v && NF > 2 {n++; c[$3]++}
  END {s = "scenarios=" n + 0; m = split("PASS WARN DIFF NONDET CRASH TIMEOUT MISS JIT VIOLATION BROKEN SKIP", k, " ")
       for (i = 1; i <= m; i++) if (k[i] in c) s = s " " k[i] "=" c[k[i]]; print s}' "$1"; }
cover_isolate() {   # app/scenario -> 0 if it passes when run alone (not on orig: its items become the baseline)
  [ "$BCV" = orig ] && return 1; local T=$RUNS/cover/results.tsv n0=0 I=$RUNS/cover-isolate.${1//\//.}.log; [ -f "$T" ] && n0=$(wc -l < "$T")
  ( source "$EV/lib/cover.sh"; cover_main "$1" ) > "$I" 2>&1
  [ "$(tail -n +$((n0 + 1)) "$T" | awk -F'\t' -v s="$1" '$2 == s {v = $3} END {print v}')" = PASS ]; }
for _g in all light heavy paper cloud; do
  _s=cover-$_g; [ $_g = all ] && _s=cover
  eval "bins_$_s() { echo \"\$B\"; }; run_$_s() { cover_suite $_g; }; parse_$_s() { cover_parse \"\$1\"; }
        totals_$_s() { cover_totals \"\$1\"; }; isolate_$_s() { cover_isolate \"\$1\"; }"
done; unset _g _s
