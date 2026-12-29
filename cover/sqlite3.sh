# SPDX-License-Identifier: BSD-2-Clause
# cover/sqlite3.sh -- the sqlite3 3.45 shell (libsqlite3, readline, zlib). Not in binCFI's suite (not installed
# there). The SQL engine through recursive CTEs, window functions, JSON, FTS5/FTS4, R*Tree, UPSERT/RETURNING,
# triggers, strict and generated columns, math and date functions; the shell's built-in extensions (series,
# sha3, decimal, ieee754, fileio, zipfile, sqlar, regexp, base64/85, uint, completion, dbstat); output modes,
# .dump/.read/.import/.backup/.recover; WAL with two processes; .system (a followed child).
CV_PROGS=(/usr/bin/sqlite3)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/echo /usr/bin/cat)

cv_setup() {
  printf 'id,name,score,when\n1,alice,90.5,2026-01-01\n2,bob,72,2026-02-15\n3,"carol, jr",88.25,2026-03-31\n4,dave,,2026-12-24\n' > people.csv
  { echo id,w,v; seq 1 3000 | awk '{printf "%d,word%d,%d\n", $1, $1 % 97, ($1 * 7919) % 1000}'; } > big.csv
  printf 'the quick brown fox\njumps over the lazy dog\nsqlite full text search engine\nbrown dogs and quick foxes\n' > docs.txt
  mkdir -p tree/sub; echo a > tree/a.txt; seq 1 500 > tree/sub/n.txt
}
Q() { x sqlite3 "$@"; local rc=$?; [ $rc = 0 ] || echo "[sqlite3 rc=$rc]"; }

sc_cte_window() { Q -header -column :memory: <<'EOF'
WITH RECURSIVE fib(n, a, b) AS (SELECT 1, 0, 1 UNION ALL SELECT n + 1, b, a + b FROM fib WHERE n < 60) SELECT n, a FROM fib WHERE n % 10 = 0;
WITH RECURSIVE x(i) AS (VALUES(0) UNION ALL SELECT i + 1 FROM x LIMIT 30), y(i) AS (VALUES(0) UNION ALL SELECT i + 1 FROM y LIMIT 12),
 m(iter, cx, cy, x, y) AS (SELECT 0, x.i * 0.1 - 2.0, y.i * 0.2 - 1.2, 0.0, 0.0 FROM x, y UNION ALL
   SELECT iter + 1, cx, cy, x * x - y * y + cx, 2.0 * x * y + cy FROM m WHERE (x * x + y * y) < 4.0 AND iter < 28),
 m2(iter, cx, cy) AS (SELECT max(iter), cx, cy FROM m GROUP BY cx, cy),
 a(t) AS (SELECT group_concat(substr(' .+*#', 1 + min(iter / 6, 4), 1), '') FROM m2 GROUP BY cy) SELECT group_concat(rtrim(t), x'0a') FROM a;
CREATE TABLE s(g TEXT, v INT); INSERT INTO s SELECT char(65 + value % 4), value * 37 % 101 FROM generate_series(1, 40);
SELECT g, v, row_number() OVER w, rank() OVER w, dense_rank() OVER w, percent_rank() OVER w, cume_dist() OVER w, ntile(3) OVER w,
       lag(v) OVER w, lead(v, 2, -1) OVER w, first_value(v) OVER w, nth_value(v, 2) OVER w,
       sum(v) OVER (PARTITION BY g ORDER BY v ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING) AS mov,
       avg(v) OVER (ORDER BY v RANGE BETWEEN 10 PRECEDING AND CURRENT ROW) AS rng,
       count(*) OVER (ORDER BY v GROUPS BETWEEN 1 PRECEDING AND 1 FOLLOWING EXCLUDE TIES) AS grp
  FROM s WINDOW w AS (PARTITION BY g ORDER BY v) ORDER BY g, v LIMIT 25;
SELECT g, group_concat(v ORDER BY v DESC), total(v) FILTER (WHERE v > 50) FROM s GROUP BY g;
EOF
}
sc_json_fts_rtree() { Q -header -box :memory: <<'EOF'
SELECT json_object('a', 1, 'b', json_array(1, 2.5, 'x', NULL), 'c', json('{"d":true}')) AS j;
SELECT key, value, type, path FROM json_tree('{"a":[1,{"b":2}],"c":"é中"}');
SELECT '{"x":{"y":[10,20,30]}}' -> '$.x.y' AS arrow, '{"x":{"y":[10,20,30]}}' ->> '$.x.y[#-1]' AS last, json_patch('{"a":1,"b":2}', '{"b":null,"c":3}') AS patch;
SELECT json_group_array(value * 2), json_group_object(value, value * value) FROM generate_series(1, 5);
SELECT json_valid('{bad'), json_error_position('{"a":1,}'), jsonb('{"a":1}') = jsonb('{ "a" : 1 }'), json(jsonb_insert('[1,2]', '$[#]', 3));
CREATE VIRTUAL TABLE d USING fts5(body, tokenize = 'porter unicode61');
INSERT INTO d(body) VALUES ('the quick brown fox'), ('jumps over the lazy dog'), ('sqlite full text search engine'), ('brown dogs and quick foxes'), ('Ünïcödé façade naïve');
SELECT rowid, highlight(d, 0, '[', ']'), snippet(d, 0, '<', '>', '...', 3), round(bm25(d), 4) FROM d WHERE d MATCH 'quick OR dog' ORDER BY rank;
SELECT rowid FROM d WHERE d MATCH 'NEAR(brown fox, 2)'; SELECT rowid FROM d WHERE d MATCH 'facade'; SELECT rowid FROM d WHERE d MATCH '"full text" NOT engin*';
CREATE VIRTUAL TABLE f4 USING fts4(t); INSERT INTO f4 VALUES ('alpha beta'), ('beta gamma'); SELECT rowid, offsets(f4), quote(matchinfo(f4)) FROM f4 WHERE f4 MATCH 'beta';
CREATE VIRTUAL TABLE r USING rtree(id, x0, x1, y0, y1);
INSERT INTO r SELECT value, value, value + 2.5, value % 7, value % 7 + 1.5 FROM generate_series(1, 200);
SELECT count(*) FROM r WHERE x0 >= 50 AND x1 <= 80 AND y0 >= 2; SELECT id FROM r WHERE x0 < 5 ORDER BY id; SELECT rtreecheck('r');
EOF
}
sc_ddl_dml() { Q -header -line t.db <<'EOF'
PRAGMA foreign_keys = ON;
CREATE TABLE a(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, n INT DEFAULT 0 CHECK (n >= 0), up TEXT GENERATED ALWAYS AS (upper(name)) STORED) STRICT;
CREATE TABLE b(id INTEGER PRIMARY KEY, aid INT REFERENCES a(id) ON DELETE CASCADE, v REAL);
CREATE TABLE log(msg TEXT); CREATE TRIGGER t1 AFTER UPDATE OF n ON a BEGIN INSERT INTO log VALUES ('n ' || old.n || '->' || new.n || ' for ' || new.name); END;
CREATE VIEW v AS SELECT a.name, count(b.id) c, sum(b.v) s FROM a LEFT JOIN b ON b.aid = a.id GROUP BY a.id;
INSERT INTO a(name, n) VALUES ('Alice', 1), ('bob', 2), ('Carol', 3) RETURNING id, up;
INSERT INTO a(name, n) VALUES ('ALICE', 10) ON CONFLICT(name) DO UPDATE SET n = n + excluded.n RETURNING *;
INSERT INTO b(aid, v) SELECT 1 + value % 3, value / 4.0 FROM generate_series(1, 20);
UPDATE a SET n = n * 2 WHERE name LIKE '%o%'; DELETE FROM a WHERE name = 'bob'; SELECT * FROM v; SELECT * FROM log;
INSERT INTO a(name, n) VALUES ('x', -1); INSERT INTO a(name, n) VALUES (NULL, 1); INSERT INTO a(name, n) VALUES ('y', 'text');
CREATE INDEX ib ON b(aid, v DESC) WHERE v > 1; ANALYZE; EXPLAIN QUERY PLAN SELECT * FROM b WHERE aid = 2 AND v > 2 ORDER BY v DESC;
SELECT name FROM sqlite_schema ORDER BY name; PRAGMA integrity_check; PRAGMA foreign_key_check; PRAGMA table_xinfo(a);
SAVEPOINT s1; DELETE FROM b; ROLLBACK TO s1; RELEASE s1; SELECT count(*) FROM b;
ATTACH 'other.db' AS o; CREATE TABLE o.t AS SELECT * FROM v; SELECT * FROM o.t; DETACH o; VACUUM; VACUUM INTO 'copy.db';
EOF
  Q copy.db 'select count(*) from b; pragma page_count;'; }
sc_functions() { Q -list :memory: <<'EOF'
SELECT printf('%5.2f|%-6s|%x|%o|%e|%q|%Q|%w|%c|%,d', 3.14159, 'ab', 255, 8, 12345.678, 'it''s', NULL, 'x"y', 'z', 1234567);
SELECT format('%s=%d', 'k', 42), char(72, 105), unicode('é'), hex(zeroblob(4)), quote(x'00ff'), typeof(1.0), instr('banana', 'na'), replace('aaa', 'a', 'bb'), trim('  x  '), ltrim('xxy', 'x');
SELECT soundex('Robert'), likely(1), unlikely(0), iif(1 > 2, 'a', 'b'), nullif(3, 3), coalesce(NULL, NULL, 'c'), ifnull(NULL, 'd'), substr('hello', -3, 2), octet_length('é'), unhex('41424344');
SELECT abs(-7), round(2.5), round(-2.567, 2), ceil(1.2), floor(-1.2), trunc(-2.7), ln(10), log10(1000), log(2, 1024), exp(1), pow(2, 70), sqrt(2), pi(), sin(1), atan2(1, 2), degrees(pi()), mod(17.5, 4), sign(-3);
SELECT date('2026-02-28', '+1 day'), datetime('2026-01-01 12:34:56', '+1 month', 'start of month', '-1 second'), strftime('%Y-%j %W %w %H:%M:%f %s', '2026-07-04 01:02:03.456');
SELECT julianday('2026-01-01') - julianday('2025-01-01'), unixepoch('2026-01-01'), datetime(1767225600, 'unixepoch'), time('12:00', '+90 minutes'), timediff('2026-03-01', '2026-01-15'), date('2026-01-31', '+1 month', 'floor');
SELECT decimal_add('0.1', '0.2'), decimal_mul('1.0000000000000000000001', '3'), decimal_cmp('2.0', '2'), ieee754(2.5), ieee754_mantissa(0.1), sha3('abc'), sha3('abc', 384), sha3_query('select 1');
SELECT 'abcde' REGEXP 'b.d', 'abc' REGEXP '^x', base64(x'00010203fffe'), base64('AAECA//+'), base85(x'deadbeef'), 'x10' < 'x9' COLLATE uint, 'x10' < 'x9';
SELECT group_concat(candidate, ' ') FROM completion('ma') ORDER BY 1; SELECT value FROM generate_series(10, 50, 15); SELECT count(*), sum(value) FROM generate_series(1, 100000);
SELECT total_changes(), changes(), sqlite_version() IS NOT NULL, sqlite_compileoption_used('ENABLE_FTS5'), random() IS NOT NULL, length(randomblob(16));
EOF
}
sc_modes_io() {
  local m; for m in ascii box column csv html insert json line list markdown qbox quote table tabs tcl; do
    step "mode $m"; Q -cmd ".mode $m" -header :memory: "select 1 as a, 'x,y' as b, NULL as c, 2.5 as d, x'4142' as e, 'q\"t' as f"; done
  Q imp.db ".import --csv people.csv people" ".import --csv big.csv big" ".schema" "select count(*), sum(score) from people" "select count(*) from big"
  Q imp.db ".mode csv" ".headers on" ".once out.csv" "select * from people" ".output out.json" ".mode json" "select * from big where rowid < 4" ".output stdout"; cat out.csv out.json
  Q imp.db ".dump" | grep -c INSERT; Q imp.db ".dump people" > d.sql; Q re.db ".read d.sql" "select * from people"; Q imp.db ".tables" ".indexes" ".databases" | sed "s#$PWD#WORK#"
  Q imp.db ".sha3sum" ".sha3sum --schema" ".stats off" ".changes on" "update big set v = 0 where rowid < 10" ".backup bk.db"; Q bk.db "select count(*) from big where v = 0"
  Q :memory: ".restore bk.db" "select count(*) from big" ".excel" 2>&1 | tail -1; Q imp.db ".schema --indent people" ".fullschema" | md5sum; }
sc_fileio_zip_sqlar() {
  Q :memory: "select name, mode, length(data) from fsdir('tree') order by name" "select writefile('w.txt', 'written by sqlite')" "select readfile('w.txt')" "select lsmode(mode) from fsdir('tree/a.txt')"
  Q -A -c -f ar.sqlar tree; Q -A -t -f ar.sqlar | sort; Q ar.sqlar "select name, sz, length(data) < sz from sqlar order by name"; mkdir x && cd x && Q -A -x -f ../ar.sqlar && find . -type f | sort | xargs sha256sum; cd ..
  Q :memory: "select name, sz, method from zipfile('ar.zip') order by 1" 2>&1 | head -2
  Q :memory: "create virtual table temp.z using zipfile('z.zip')" "insert into temp.z(name, mtime, data) values ('a.txt', 1767225600, 'hello zip'), ('dir/b.txt', 1767225600, zeroblob(1000))" "select name, sz, method from temp.z order by 1"
  Q :memory: "select name, sz, rawdata IS NOT NULL from zipfile('z.zip') order by name" "select data from zipfile('z.zip') where name = 'a.txt'"; Q -A -c -f ar2.sqlar --verbose tree 2>&1 | sort | head -4; }
sc_wal_two_procs() {
  Q w.db "pragma journal_mode = wal" "create table t(x)" "insert into t select value from generate_series(1, 1000)"
  Q w.db "begin" "insert into t values (-1)" ".system sleep 0.5" "commit" & local p=$!; sleep 0.2
  Q w.db "select count(*) from t" ".timeout 3000" "insert into t values (-2)" "select count(*), min(x) from t"; wait $p
  Q w.db "pragma wal_checkpoint(truncate)" "pragma journal_mode = delete" "select count(*) from t" "pragma integrity_check"; ls w.db*; }
sc_shell_misc() {
  Q :memory: ".system echo from .system" ".shell echo from .shell" ".print a\tb" ".parameter set :p 41" "select :p + 1" ".nullvalue NUL" "select null" ".width 5 10" ".mode column" "select 'abcdefgh', 'x'"
  Q :memory: ".bail on" "select 1" "select bad syntax" "select 2"; Q :memory: ".show" | grep -v -E 'filename|^ *cd|output'; Q -version | cut -d' ' -f1 | grep -c .; Q -help 2>&1 | wc -l
  Q :memory: "create table t(a); insert into t values (1)" ".expert" "select * from t where a = 1" 2>&1 | head -5
  printf 'select 1;\n.quit\nselect 2;\n' | Q; printf 'create table q(x);\ninsert into q values (1),(2);\nselect sum(x) from q;\n' | Q -batch -echo; Q -safe :memory: "select readfile('/etc/hostname')" 2>&1 | head -1
  Q -cmd "select 'cmd'" :memory: "select 'arg'"; Q -bail -cmd ".mode list" nonexistent_dir/x.db "select 1" 2>&1 | head -1; }
sc_large_txn() { Q big.db <<'EOF'
PRAGMA cache_size = 100; PRAGMA page_size = 1024;
CREATE TABLE t(id INTEGER PRIMARY KEY, k TEXT, v BLOB);
BEGIN; INSERT INTO t(k, v) SELECT hex(sha3(value)), zeroblob(value % 500) FROM generate_series(1, 30000); COMMIT;
CREATE INDEX ik ON t(k); SELECT count(*), sum(length(v)), min(k), max(k) FROM t;
DELETE FROM t WHERE id % 3 = 0; PRAGMA incremental_vacuum; SELECT count(*) FROM t;
SELECT name, sum(pgsize) > 0 FROM dbstat GROUP BY name ORDER BY name; PRAGMA integrity_check; REINDEX; VACUUM;
SELECT k FROM t ORDER BY k LIMIT 3; SELECT count(DISTINCT substr(k, 1, 2)) FROM t;
EOF
}
