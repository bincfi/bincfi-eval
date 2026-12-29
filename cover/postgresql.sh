# SPDX-License-Identifier: BSD-2-Clause
# cover/postgresql.sh -- PostgreSQL 16 (Ubuntu's postgresql-16): SQL from plain DML to recursive CTEs, window
# functions, JSONB with GIN indexes, full-text search (snowball stemmers), arrays, regular expressions and ICU
# collations; PL/pgSQL functions, triggers, procedures with transaction control and exception handling; the contrib
# extensions pgcrypto, hstore, pg_trgm and uuid-ossp; parallel query and parallel index builds (workers forced);
# pg_dump/pg_restore, pg_dumpall and COPY in text, CSV and binary; physical streaming replication to a standby made
# with pg_basebackup, then its promotion, and logical replication to a third server; pgbench with its own script.
# jit=off everywhere: PostgreSQL's LLVM JIT is a known gap (C02), not covered here, and llvmjit.so is left out of
# the prewarm. The cluster is initialized once (initdb, original) outside the work tree; each scenario starts from
# a copy in $TMPDIR. postgres and the client programs run protected; the server log goes to srv.err.
PGB=/usr/lib/postgresql/16/bin
freeport() { local p; while :; do p=$(shuf -i 20000-55000 -n 1); ss -Htan "( sport = :$p )" | grep -q . || { echo "$p"; return; }; done; }
CV_PROGS=($PGB/postgres $PGB/psql $PGB/pg_dump $PGB/pg_restore $PGB/pg_dumpall $PGB/pg_basebackup $PGB/pgbench $PGB/pg_ctl)
CV_MANIFESTS=("/usr/lib/postgresql/16/lib/*.so")
CV_PREWARM_EXCLUDE=(llvmjit.so)
CV_TIMEOUT=900

cv_setup() {
  local D=$CV_W/pg-init; rm -rf "$D"
  $PGB/initdb -D "$D" -U postgres -A trust -E UTF8 --locale=C.UTF-8 --no-sync > "$CV_W/pg-init.log" 2>&1 || { tail -5 "$CV_W/pg-init.log"; return 1; }
  echo "$D" > datadir.path
  seq 1 3000 | awk '{printf "%d\tname %d\t%d.%02d\t{%d,%d}\n", $1, $1, $1 % 997, $1 % 100, $1 % 7, $1 % 11}' > items.tsv
}
pgd() {   # name port [-c settings...] -> a protected postgres on a copy of the initialized cluster
  local n=$1 p=$2; shift 2; rm -rf "$TMPDIR/$n"; cp -a "$(cat datadir.path)" "$TMPDIR/$n"; pgrun "$n" "$p" "$@"; }
pgrun() { # name port [-c settings...] -> postgres on the data directory $TMPDIR/name as it is
  local n=$1 p=$2; shift 2; mkdir -p "$TMPDIR/sock-$n"
  xb $PGB/postgres -D "$TMPDIR/$n" -p "$p" -c listen_addresses=127.0.0.1 -c unix_socket_directories="$TMPDIR/sock-$n" -c jit=off \
     -c fsync=off -c timezone=UTC -c log_timezone=UTC -c shared_buffers=32MB -c max_wal_senders=5 "$@"
  eval "PG_$n=\$!"; cv_wait_port "$p" 600; pgready "$n" "$p"; }
pgready() { local i; for i in $(seq 1 300); do $PGB/pg_isready -q -U postgres -h "$TMPDIR/sock-$1" -p "$2" && return 0; sleep 0.1; done; echo "pgready: $1 not ready" >&2; }
pgstop() { local n; for n in "$@"; do eval "kill -INT \$PG_$n; cv_exit \$PG_$n 60"; done; }   # fast shutdown
q() {   # name port [psql args] -> the protected psql, unaligned, errors shown and not fatal
  local n=$1 p=$2; shift 2; x $PGB/psql -X -q -A -h "$TMPDIR/sock-$n" -p "$p" -U postgres -v VERBOSITY=terse "$@" 2>&1; }

sc_sql() {
  local P=$CV_PORT; pgd s $P
  q s $P <<EOF
CREATE COLLATION de_icu (provider = icu, locale = 'de-DE'); CREATE COLLATION num_icu (provider = icu, locale = 'en-u-kn-true');
CREATE TABLE item (id int PRIMARY KEY, name text, price numeric(8,2), tags int[]);
\copy item FROM 'items.tsv'
CREATE TABLE cust (id serial PRIMARY KEY, name text, city text, born date, meta jsonb);
INSERT INTO cust (name, city, born, meta) VALUES ('Ann','Oslo','1980-02-29','{"tags":["a","b"],"vip":true}'), ('Bob','Lima','1975-07-04','{"tags":[],"vip":false}'),
 ('Çelik','İzmir','1990-12-31','{"tags":["c"],"score":9.5}'), ('Dörte','Köln','2001-01-01','{"tags":["a"],"addr":{"zip":"50667"}}'), ('eve','oslo',NULL,'{}');
CREATE INDEX ON cust USING gin (meta jsonb_path_ops);
CREATE TABLE ord (id serial, cust int REFERENCES cust, item int REFERENCES item, qty int, at timestamptz);
INSERT INTO ord (cust, item, qty, at) SELECT 1 + g % 5, 1 + (g * 37) % 3000, 1 + g % 4, '2026-01-01'::timestamptz + g * interval '7 hours' FROM generate_series(1, 2000) g;
SELECT c.name, count(*), sum(o.qty * i.price) FROM cust c JOIN ord o ON o.cust = c.id JOIN item i ON i.id = o.item GROUP BY c.name ORDER BY c.name;
SELECT name, city FROM cust ORDER BY name COLLATE de_icu; SELECT x FROM (VALUES ('a10'),('a9'),('a100')) v(x) ORDER BY x COLLATE num_icu;
SELECT upper(name), lower(city), initcap('hello wörld'), length(name), octet_length(name) FROM cust ORDER BY id;
WITH RECURSIVE fib(n, a, b) AS (SELECT 1, 0::numeric, 1::numeric UNION ALL SELECT n + 1, b, a + b FROM fib WHERE n < 90) SELECT n, a FROM fib WHERE n % 15 = 0;
SELECT cust, at::date, qty, sum(qty) OVER w, rank() OVER (PARTITION BY cust ORDER BY qty DESC, id), lag(qty) OVER w FROM ord WINDOW w AS (PARTITION BY cust ORDER BY id) ORDER BY id LIMIT 12;
SELECT date_trunc('month', at) m, count(*), percentile_cont(0.5) WITHIN GROUP (ORDER BY qty) FROM ord GROUP BY m ORDER BY m;
SELECT name, meta->'tags', meta #>> '{addr,zip}', jsonb_array_length(meta->'tags') FROM cust WHERE meta @> '{"tags":["a"]}' ORDER BY id;
SELECT jsonb_pretty(jsonb_build_object('n', count(*), 'names', jsonb_agg(name ORDER BY name))) FROM cust;
SELECT jsonb_path_query_array(meta, '$.tags[*] ? (@ != "b")') FROM cust ORDER BY id;
SELECT to_tsvector('english', 'The quick brown foxes jumped over lazy dogs'), to_tsvector('german', 'Die Häuser wurden gebaut');
SELECT ts_rank(to_tsvector('english', d), q)::numeric(6,4), d FROM (VALUES ('running fast databases'), ('a database that runs'), ('nothing here')) v(d),
  to_tsquery('english', 'run & database') q WHERE to_tsvector('english', d) @@ q ORDER BY 1 DESC, 2;
SELECT tags, array_length(tags, 1), 3 = ANY(tags), array_agg(id ORDER BY id) FROM item WHERE id < 200 GROUP BY tags ORDER BY tags LIMIT 5;
SELECT regexp_replace('2026-12-28 and 2027-01-01', '(\d{4})-(\d\d)-(\d\d)', '\3/\2/\1', 'g'), regexp_matches('a1b22c333', '[0-9]+', 'g');
SELECT 1e300::float8 * 1e10;
SELECT 2::numeric ^ 200, sqrt(2::numeric(40,30)), 1e300::float8 * 10, (-7) % 3, 7 / 2, 7 / 2.0, round(2.5), round(-2.5::float8);
SELECT to_char('2026-12-28 13:14:15'::timestamp, 'Day DD Mon YYYY HH24:MI:SS'), age('2026-12-28', '1980-02-29'), extract(epoch FROM interval '3 days 4 hours');
SELECT md5(string_agg(name || price, ',' ORDER BY id)) FROM item;
SELECT 1/0; SELECT * FROM nosuch; INSERT INTO ord (cust) VALUES (99);
EOF
  pgstop s; }
sc_plpgsql_ext() {
  local P=$CV_PORT; pgd s $P
  q s $P <<'EOF'
CREATE EXTENSION pgcrypto; CREATE EXTENSION hstore; CREATE EXTENSION pg_trgm; CREATE EXTENSION "uuid-ossp";
CREATE TABLE acct (id int PRIMARY KEY, owner text, bal numeric NOT NULL CHECK (bal >= 0), changed int DEFAULT 0);
CREATE TABLE audit (n serial, acct int, old numeric, new numeric, op text);
CREATE FUNCTION trg() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'UPDATE' THEN NEW.changed := OLD.changed + 1; INSERT INTO audit (acct, old, new, op) VALUES (NEW.id, OLD.bal, NEW.bal, TG_OP);
  ELSIF TG_OP = 'DELETE' THEN INSERT INTO audit (acct, old, op) VALUES (OLD.id, OLD.bal, TG_OP); RETURN OLD; END IF; RETURN NEW; END $$;
CREATE TRIGGER t BEFORE UPDATE OR DELETE ON acct FOR EACH ROW EXECUTE FUNCTION trg();
INSERT INTO acct (id, owner, bal) SELECT g, 'o' || g, g * 100 FROM generate_series(1, 5) g;
CREATE PROCEDURE transfer(a int, b int, amt numeric) LANGUAGE plpgsql AS $$ BEGIN
  BEGIN UPDATE acct SET bal = bal - amt WHERE id = a; UPDATE acct SET bal = bal + amt WHERE id = b;
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'transfer % -> % of % refused: %', a, b, amt, SQLERRM; END;
  COMMIT; END $$;
CALL transfer(5, 1, 250); CALL transfer(1, 2, 10000);
CREATE PROCEDURE batches() LANGUAGE plpgsql AS $$ DECLARE i int; BEGIN
  FOR i IN 1..4 LOOP UPDATE acct SET bal = bal + i WHERE id = i; IF i % 2 = 0 THEN COMMIT; ELSE ROLLBACK; END IF; END LOOP; END $$;
CALL batches();
SELECT * FROM acct ORDER BY id; SELECT * FROM audit ORDER BY n;
CREATE FUNCTION fact(n int) RETURNS numeric LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN IF n <= 1 THEN RETURN 1; END IF; RETURN n * fact(n - 1); END $$;
SELECT fact(30);
CREATE FUNCTION words(t text) RETURNS TABLE (w text, n int) LANGUAGE plpgsql AS $$ DECLARE r record; BEGIN
  FOR r IN SELECT x, count(*) c FROM regexp_split_to_table(lower(t), '\W+') x WHERE x <> '' GROUP BY x ORDER BY 2 DESC, 1 LOOP w := r.x; n := r.c; RETURN NEXT; END LOOP; END $$;
SELECT * FROM words('the cat and the hat and the bat');
DO $$ DECLARE v int; BEGIN BEGIN v := 1 / 0; EXCEPTION WHEN division_by_zero THEN RAISE NOTICE 'caught: % (%)', SQLERRM, SQLSTATE; END;
  BEGIN PERFORM fact(-1) FROM acct WHERE id = 99 FOR UPDATE; RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'custom', HINT = 'h';
  EXCEPTION WHEN raise_exception THEN RAISE NOTICE 'caught custom: %', SQLERRM; END; END $$;
SELECT encode(digest('abc', 'sha256'), 'hex'), encode(hmac('data', 'key', 'sha1'), 'hex'), crypt('secret', '$1$saltsalt$'), crypt('secret', '$2a$06$abcdefghijklmnopqrstuu');
SELECT pgp_sym_decrypt(pgp_sym_encrypt('round trip', 'pw', 'cipher-algo=aes256'), 'pw'), length(gen_random_bytes(16));
SELECT encode(decrypt(encrypt('sixteen byte msg', 'k0123456789abcde', 'aes'), 'k0123456789abcde', 'aes'), 'escape');
SELECT 'a=>1, b=>"x y", c=>NULL'::hstore -> 'b', akeys('a=>1,b=>2'::hstore), 'a=>1'::hstore || 'b=>2'::hstore, hstore_to_json('k=>v');
SELECT similarity('postgresql', 'postgre'), show_trgm('cat'), 'word' <% 'two words';
CREATE TABLE names (n text); INSERT INTO names SELECT 'name ' || g FROM generate_series(1, 2000) g; CREATE INDEX ON names USING gin (n gin_trgm_ops);
SET enable_seqscan = off; SELECT n FROM names WHERE n % 'name 1999' ORDER BY similarity(n, 'name 1999') DESC, n LIMIT 3; RESET enable_seqscan;
SELECT uuid_generate_v5(uuid_ns_url(), 'https://bincfi.dev'), uuid_generate_v3(uuid_ns_dns(), 'example.org'), length(uuid_generate_v4()::text);
EOF
  pgstop s; }
sc_parallel_maint() {
  local P=$CV_PORT; pgd s $P -c max_worker_processes=8 -c max_parallel_workers=4 -c max_parallel_maintenance_workers=2
  q s $P <<'EOF'
CREATE TABLE big (id int, g int, v float8, s text); INSERT INTO big SELECT i, i % 97, sqrt(i), md5(i::text) FROM generate_series(1, 400000) i;
CREATE TABLE dim (g int PRIMARY KEY, label text); INSERT INTO dim SELECT g, 'group ' || g FROM generate_series(0, 96) g;
ANALYZE big; ANALYZE dim;
SET max_parallel_workers_per_gather = 4; SET parallel_setup_cost = 0; SET parallel_tuple_cost = 0; SET min_parallel_table_scan_size = 0; SET parallel_leader_participation = off;
EXPLAIN (COSTS OFF) SELECT g, count(*), sum(v) FROM big GROUP BY g;
SELECT g, count(*), round(sum(v)::numeric, 3), min(s), max(s) FROM big GROUP BY g ORDER BY g LIMIT 6;
SELECT count(*), round(sum(v)::numeric, 3) FROM big WHERE s LIKE '%ab%';
SET enable_mergejoin = off; SET enable_nestloop = off;
SELECT d.label, count(*) FROM big b JOIN dim d ON d.g = b.g WHERE b.id % 3 = 0 GROUP BY d.label ORDER BY count(*) DESC, d.label LIMIT 5;
RESET ALL;
CREATE INDEX big_s ON big (s); CREATE INDEX CONCURRENTLY big_gv ON big (g, v);
SELECT indexrelid::regclass, indisvalid, indisready FROM pg_index WHERE indrelid = 'big'::regclass ORDER BY 1::text;
DELETE FROM big WHERE id % 4 = 0; VACUUM (ANALYZE) big; REINDEX TABLE big; CLUSTER big USING big_s;
SELECT count(*), min(id), max(id), pg_relation_size('big') > 0 FROM big;
SET enable_seqscan = off; SELECT id, s FROM big WHERE s < '01' ORDER BY s LIMIT 3;
EOF
  # the workers really ran: EXPLAIN ANALYZE says how many were launched (parallel_leader_participation off)
  q s $P -t -c "SET max_parallel_workers_per_gather = 4; SET parallel_setup_cost = 0; SET parallel_tuple_cost = 0; SET parallel_leader_participation = off; SET min_parallel_table_scan_size = 0;" \
     -c "EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF) SELECT count(*) FROM big" | grep -oE 'Workers (Planned|Launched): [0-9]+'
  pgstop s; }
sc_dump_restore() {
  local P=$CV_PORT; pgd s $P
  sed "s#@T@#$TMPDIR#g" <<'EOF' | q s $P
CREATE ROLE app LOGIN PASSWORD 'pw'; CREATE DATABASE shop OWNER app;
\c shop
CREATE TABLE item (id int PRIMARY KEY, name text, price numeric(8,2), tags int[]);
\copy item FROM 'items.tsv'
CREATE TABLE note (id serial PRIMARY KEY, item int REFERENCES item, body text, doc jsonb, bin bytea, at timestamptz DEFAULT '2026-12-28 10:00+00');
INSERT INTO note (item, body, doc, bin) SELECT g, repeat('é', g % 5) || E'\ttab\nline', jsonb_build_object('g', g), decode(md5(g::text), 'hex') FROM generate_series(1, 500) g;
CREATE VIEW cheap AS SELECT id, name FROM item WHERE price < 10; CREATE SEQUENCE seq START 42; SELECT nextval('seq');
CREATE FUNCTION total() RETURNS numeric LANGUAGE sql AS 'SELECT sum(price) FROM item';
COPY item TO '@T@/item.csv' (FORMAT csv, HEADER); COPY note TO '@T@/note.bin' (FORMAT binary);
CREATE TABLE note2 (LIKE note); COPY note2 FROM '@T@/note.bin' (FORMAT binary);
CREATE TABLE item2 (LIKE item); COPY item2 FROM '@T@/item.csv' (FORMAT csv, HEADER);
SELECT (SELECT md5(string_agg(n::text, '' ORDER BY id)) FROM note n) = (SELECT md5(string_agg(n::text, '' ORDER BY id)) FROM note2 n) AS binary_copy_same,
       (SELECT md5(string_agg(i::text, '' ORDER BY id)) FROM item i) = (SELECT md5(string_agg(i::text, '' ORDER BY id)) FROM item2 i) AS csv_copy_same;
EOF
  local dig="SELECT md5(string_agg(t, '')) FROM (SELECT (SELECT md5(string_agg(i::text, '' ORDER BY id)) FROM item i) || (SELECT md5(string_agg(n::text, '' ORDER BY id)) FROM note n) || (SELECT total()) || (SELECT count(*) FROM cheap) || (SELECT last_value FROM seq) AS t) z"
  q s $P -t -d shop -c "$dig"
  step "pg_dump -Fc, pg_restore into a new database"
  x $PGB/pg_dump -h "$TMPDIR/sock-s" -p $P -U postgres -Fc -f "$TMPDIR/shop.dump" shop; echo "pg_dump: $?"
  x $PGB/pg_restore -l "$TMPDIR/shop.dump" | grep -E '^[0-9]+;' | awk '{$1=""; $2=""; $3=""; print}' | sort | head -30
  q s $P -c 'CREATE DATABASE shop2 OWNER app'
  x $PGB/pg_restore -h "$TMPDIR/sock-s" -p $P -U postgres -d shop2 -j 2 "$TMPDIR/shop.dump"; echo "pg_restore: $?"; q s $P -t -d shop2 -c "$dig"
  step "plain pg_dump through psql, and pg_dumpall"
  x $PGB/pg_dump -h "$TMPDIR/sock-s" -p $P -U postgres shop > "$TMPDIR/shop.sql"; q s $P -c 'CREATE DATABASE shop3'; q s $P -d shop3 -f "$TMPDIR/shop.sql" | sort | uniq -c
  q s $P -t -d shop3 -c "$dig"
  x $PGB/pg_dumpall -h "$TMPDIR/sock-s" -p $P -U postgres --globals-only | grep -E '^(CREATE|ALTER) ROLE' | sed 's/PASSWORD .*/PASSWORD .../'
  x $PGB/pg_dumpall -h "$TMPDIR/sock-s" -p $P -U postgres | grep -cE '^COPY '
  pgstop s; }
sc_replication() {
  local P=$CV_PORT S=$CV_PORT2 L i; L=$(freeport)
  pgd pri $P -c wal_level=logical -c hot_standby_feedback=on
  q pri $P <<'EOF'
CREATE TABLE kv (k int PRIMARY KEY, v text); INSERT INTO kv SELECT g, 'v' || g FROM generate_series(1, 1000) g;
CREATE PUBLICATION pub FOR TABLE kv;
EOF
  step "pg_basebackup and a streaming standby"
  x $PGB/pg_basebackup -h "$TMPDIR/sock-pri" -p $P -U postgres -D "$TMPDIR/std" -R -X stream -c fast --no-sync; echo "pg_basebackup: $?"
  pgrun std $S
  q std $S -t -c 'SELECT pg_is_in_recovery(), count(*) FROM kv'
  q pri $P -c "UPDATE kv SET v = v || '+' WHERE k % 10 = 0; INSERT INTO kv VALUES (1001, 'late'); DELETE FROM kv WHERE k <= 5"
  local lsn; lsn=$(q pri $P -t -c 'SELECT pg_current_wal_lsn()')
  for i in $(seq 1 300); do [ "$(q std $S -t -c "SELECT pg_last_wal_replay_lsn() >= '$lsn'")" = t ] && break; sleep 0.1; done
  q std $S -t -c "SELECT count(*), md5(string_agg(k || v, ',' ORDER BY k)) FROM kv"; q pri $P -t -c "SELECT count(*), md5(string_agg(k || v, ',' ORDER BY k)) FROM kv"
  q std $S -c "INSERT INTO kv VALUES (0, 'no')"
  q pri $P -t -c "SELECT state, sync_state FROM pg_stat_replication"
  step "promotion"; x $PGB/pg_ctl promote -D "$TMPDIR/std" -w > /dev/null; echo "promote: $?"
  q std $S -t -c "SELECT pg_is_in_recovery()"; q std $S -c "INSERT INTO kv VALUES (0, 'now writable')"; q std $S -t -c "SELECT v FROM kv WHERE k = 0"
  step "logical replication to a third server"
  pgd sub "$L"
  q sub "$L" -c 'CREATE TABLE kv (k int PRIMARY KEY, v text)' -c "CREATE SUBSCRIPTION s CONNECTION 'host=127.0.0.1 port=$P user=postgres dbname=postgres' PUBLICATION pub"
  for i in $(seq 1 300); do [ "$(q sub "$L" -t -c "SELECT count(*) FROM pg_subscription_rel WHERE srsubstate <> 'r'")" = 0 ] && break; sleep 0.1; done
  q pri $P -c "INSERT INTO kv VALUES (2000, 'after sync')" -c "UPDATE kv SET v = 'changed' WHERE k = 6"
  lsn=$(q pri $P -t -c 'SELECT pg_current_wal_lsn()')
  for i in $(seq 1 300); do [ "$(q pri $P -t -c "SELECT bool_and(confirmed_flush_lsn >= '$lsn') FROM pg_replication_slots WHERE slot_type = 'logical'")" = t ] && break; sleep 0.1; done
  q sub "$L" -t -c "SELECT count(*), md5(string_agg(k || v, ',' ORDER BY k)) FROM kv"; q pri $P -t -c "SELECT count(*), md5(string_agg(k || v, ',' ORDER BY k)) FROM kv"
  q sub "$L" -c 'DROP SUBSCRIPTION s'
  pgstop sub std pri; }
sc_pgbench() {
  local P=$CV_PORT; pgd s $P -c max_connections=40
  step "pgbench -i"; x $PGB/pgbench -h "$TMPDIR/sock-s" -p $P -U postgres -i -s 2 -q --foreign-keys postgres 2>&1 | grep -oE '^(creating|generating|vacuuming|creating primary keys|creating foreign keys|done)[a-z ]*' | sort -u
  step "the built-in TPC-B-like script, 4 clients x 250 transactions"
  x $PGB/pgbench -h "$TMPDIR/sock-s" -p $P -U postgres -c 4 -j 2 -t 250 --random-seed=7 -n postgres 2>&1 \
    | grep -E '^(transaction type|scaling factor|query mode|number of clients|number of threads|number of transactions actually processed|number of failed)'
  q s $P -t -c "SELECT count(*) FROM pgbench_history" -c "SELECT (SELECT sum(abalance) FROM pgbench_accounts) = (SELECT sum(delta) FROM pgbench_history),
     (SELECT sum(bbalance) FROM pgbench_branches) = (SELECT sum(delta) FROM pgbench_history), (SELECT sum(tbalance) FROM pgbench_tellers) = (SELECT sum(delta) FROM pgbench_history)"
  step "a custom script with meta-commands, prepared statements"
  cat > "$TMPDIR/custom.sql" <<'EOF'
\set id random(1, 200000)
\set d random_gaussian(-100, 100, 2.5)
\if :client_id = 0
\set tag 1
\else
\set tag 2
\endif
BEGIN;
UPDATE pgbench_accounts SET abalance = abalance + :d WHERE aid = :id;
SELECT abalance FROM pgbench_accounts WHERE aid = :id \gset
INSERT INTO pgbench_history (tid, bid, aid, delta, mtime, filler) VALUES (:tag, 1, :id, :d, now(), 'custom');
END;
EOF
  x $PGB/pgbench -h "$TMPDIR/sock-s" -p $P -U postgres -c 3 -j 3 -t 200 -M prepared --random-seed=7 -n -f "$TMPDIR/custom.sql" postgres 2>&1 \
    | grep -E '^(number of transactions actually processed|number of failed|query mode)|abort|ERROR'
  q s $P -t -c "SELECT count(*), count(*) FILTER (WHERE tid = 1) FROM pgbench_history WHERE filler = 'custom'" \
     -c "SELECT (SELECT sum(abalance) FROM pgbench_accounts) = (SELECT sum(delta) FROM pgbench_history)"
  pgstop s; }
