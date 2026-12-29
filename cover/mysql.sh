# SPDX-License-Identifier: BSD-2-Clause
# cover/mysql.sh -- MySQL 8.0 (Ubuntu's mysql-server-8.0; MariaDB has its own suite): mysqld with InnoDB, SQL from
# plain DML to JSON, window functions, recursive CTEs, full-text and spatial indexes, ICU regular expressions,
# collations, stored procedures, triggers, events and prepared statements; caching_sha2_password over TLS
# (OpenSSL); mysqldump, mysqlpump, mysqlimport, mysqlcheck, mysqladmin, mysqlshow, mysqlbinlog over the binary log;
# GTID replication from a protected source to a protected replica; concurrent load with mysqlslap. The data
# directory is initialized once (mysqld --initialize-insecure, original) outside the work tree; each scenario starts
# from a copy in $TMPDIR. mysqld and the clients run protected.
CV_PROGS=(/usr/sbin/mysqld /usr/bin/mysql /usr/bin/mysqldump /usr/bin/mysqlpump /usr/bin/mysqladmin /usr/bin/mysqlcheck
          /usr/bin/mysqlimport /usr/bin/mysqlshow /usr/bin/mysqlbinlog /usr/bin/mysqlslap)
CV_MANIFESTS=("/usr/lib/mysql/plugin/*.so")
CV_TIMEOUT=900

cv_setup() {
  local D=$CV_W/mysql-init; rm -rf "$D"
  /usr/sbin/mysqld --no-defaults --initialize-insecure --datadir="$D" --basedir=/usr --innodb-redo-log-capacity=16M \
    --log-error="$CV_W/mysql-init.log" || { tail -5 "$CV_W/mysql-init.log"; return 1; }
  echo "$D" > datadir.path
  cat > ft.txt <<'EOF'
1	MySQL Tutorial	DBMS stands for DataBase management system and MySQL is one
2	How To Use MySQL Well	After you went through a tutorial you will learn
3	Optimizing MySQL	In this tutorial we show how to optimize queries
4	1001 MySQL Tricks	Never run mysqld as root and other tricks
5	MySQL vs. YourSQL	In the following database comparison we compare
6	MySQL Security	When configured properly MySQL is secure
EOF
  seq 1 5000 | awk '{printf "%d\tname%d\t%d.%02d\n", $1, $1, $1 % 997, $1 % 100}' > items.txt
}
MD=/usr/sbin/mysqld
srv() {   # name port [extra args] -> a protected mysqld on a copy of the initialized data directory
  local n=$1 p=$2; shift 2; rm -rf "$TMPDIR/$n"; cp -a "$(cat datadir.path)" "$TMPDIR/$n"; rm -f "$TMPDIR/$n/auto.cnf"   # its own server UUID
  xb $MD --no-defaults --datadir="$TMPDIR/$n" --basedir=/usr --port="$p" --bind-address=127.0.0.1 --socket="$TMPDIR/$n.sock" \
    --mysqlx=OFF --log-error="$TMPDIR/$n.err" --pid-file="$TMPDIR/$n.pid" --secure-file-priv="$PWD" --innodb-redo-log-capacity=16M \
    --tmpdir="$TMPDIR" --default-time-zone=+00:00 --performance-schema=OFF --innodb-buffer-pool-size=64M "$@"
  eval "MP_$n=\$!"; cv_wait_port "$p" 600 || tail -5 "$TMPDIR/$n.err"; cv_wait_file "$TMPDIR/$n.sock" 600; }   # the clients use the socket, made after the port
stopd() { local n; for n in "$@"; do mysqladmin -uroot --socket="$TMPDIR/$n.sock" shutdown 2> /dev/null; eval "cv_exit \$MP_$n 60"; done; }
m() { x mysql -uroot --socket="$TMPDIR/s.sock" --batch "$@"; }   # protected client on the main server

sc_sql() {
  srv s "$CV_PORT"
  sed "s#'ft.txt'#'$PWD/ft.txt'#" <<'EOF' | m   # secure-file-priv wants the absolute path
CREATE DATABASE shop CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci; USE shop;
CREATE TABLE cust (id INT PRIMARY KEY AUTO_INCREMENT, name VARCHAR(64), city VARCHAR(32), born DATE, meta JSON, INDEX (city));
INSERT INTO cust (name, city, born, meta) VALUES ('Ann', 'Oslo', '1980-02-29', '{"tags": ["a", "b"], "vip": true}'),
  ('Bob', 'Lima', '1975-07-04', '{"tags": [], "vip": false}'), ('Çelik', 'İzmir', '1990-12-31', '{"tags": ["c"], "score": 9.5}'),
  ('Dana', 'Oslo', '2001-01-01', NULL), ('Émile', 'Lyon', '1969-07-20', '{"vip": true}');
CREATE TABLE orders (id INT PRIMARY KEY, cust INT, amount DECIMAL(10, 2), at DATETIME, FOREIGN KEY (cust) REFERENCES cust(id));
INSERT INTO orders WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < 200)
  SELECT n, 1 + n % 5, ROUND((n * 37) % 1000 / 3, 2), '2026-01-01' + INTERVAL n HOUR FROM s;
SELECT c.name, COUNT(*), SUM(o.amount), MAX(o.at) FROM cust c JOIN orders o ON o.cust = c.id GROUP BY c.name ORDER BY 1;
SELECT name, city, RANK() OVER (PARTITION BY city ORDER BY born) r, LAG(name) OVER (ORDER BY id) prev FROM cust ORDER BY id;
SELECT cust, amount, SUM(amount) OVER (PARTITION BY cust ORDER BY id ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) mov FROM orders WHERE id <= 12 ORDER BY id;
SELECT name, JSON_EXTRACT(meta, '$.tags[0]'), meta->>'$.vip', JSON_LENGTH(meta) FROM cust ORDER BY id;
SELECT JSON_OBJECTAGG(name, city) FROM cust; SELECT JSON_PRETTY(JSON_ARRAYAGG(JSON_OBJECT('n', name, 'y', YEAR(born)))) FROM cust;
SELECT * FROM JSON_TABLE('[{"a":1,"b":[1,2]},{"a":2,"b":[3]}]', '$[*]' COLUMNS (a INT PATH '$.a', NESTED PATH '$.b[*]' COLUMNS (b INT PATH '$'))) jt;
SELECT name FROM cust WHERE name REGEXP '^[ÇÉ]' ORDER BY name; SELECT REGEXP_REPLACE('a1b22c333', '[0-9]+', '#'), REGEXP_SUBSTR('x foo123 y', 'foo[0-9]+');
SELECT name FROM cust ORDER BY name COLLATE utf8mb4_0900_as_cs; SELECT UPPER('straße'), LOWER('İ'), CHAR_LENGTH('çé'), LENGTH('çé');
SELECT DATE_FORMAT('2026-12-28 13:14:15', '%W %D %M %Y %H:%i'), DATEDIFF('2026-12-28', '2000-01-01'), TIMESTAMPDIFF(MONTH, '2020-02-29', '2026-12-28');
SELECT SHA2('abc', 256), MD5('abc'), HEX(AES_ENCRYPT('secret', 'key')), CRC32('abc'), UUID_TO_BIN('6ccd780c-baba-1026-9564-5b8c656024db') IS NOT NULL;
CREATE TABLE doc (id INT PRIMARY KEY, title VARCHAR(200), body TEXT, FULLTEXT (title, body)) ENGINE=InnoDB;
LOAD DATA INFILE 'ft.txt' INTO TABLE doc;
SELECT id, ROUND(MATCH (title, body) AGAINST ('database tutorial'), 4) s FROM doc WHERE MATCH (title, body) AGAINST ('database tutorial') ORDER BY s DESC, id;
SELECT id FROM doc WHERE MATCH (title, body) AGAINST ('+MySQL -YourSQL' IN BOOLEAN MODE) ORDER BY id;
CREATE TABLE place (id INT PRIMARY KEY, pt POINT NOT NULL SRID 4326, SPATIAL INDEX (pt));
INSERT INTO place VALUES (1, ST_GeomFromText('POINT(59.91 10.75)', 4326)), (2, ST_GeomFromText('POINT(-12.05 -77.04)', 4326)), (3, ST_GeomFromText('POINT(45.76 4.84)', 4326));
SELECT a.id, b.id, ROUND(ST_Distance_Sphere(a.pt, b.pt) / 1000) km FROM place a JOIN place b ON a.id < b.id ORDER BY 1, 2;
SELECT ST_AsText(ST_Buffer(ST_GeomFromText('POINT(0 0)'), 1, ST_Buffer_Strategy('point_square'))), ST_Area(ST_GeomFromText('POLYGON((0 0,4 0,4 3,0 0))'));
DELIMITER //
CREATE PROCEDURE fib(IN n INT, OUT r BIGINT) BEGIN DECLARE a BIGINT DEFAULT 0; DECLARE b BIGINT DEFAULT 1; DECLARE i INT DEFAULT 0;
  WHILE i < n DO SET b = a + b; SET a = b - a; SET i = i + 1; END WHILE; SET r = a; END //
CREATE FUNCTION grade(x DECIMAL(10,2)) RETURNS CHAR(1) DETERMINISTIC RETURN CASE WHEN x > 250 THEN 'A' WHEN x > 100 THEN 'B' ELSE 'C' END //
CREATE TRIGGER audit BEFORE UPDATE ON cust FOR EACH ROW BEGIN IF NEW.city <> OLD.city THEN SET NEW.meta = JSON_SET(COALESCE(OLD.meta, '{}'), '$.moved_from', OLD.city); END IF; END //
DELIMITER ;
CALL fib(90, @r); SELECT @r; SELECT grade(amount), COUNT(*) FROM orders GROUP BY 1 ORDER BY 1;
UPDATE cust SET city = 'Bergen' WHERE name = 'Dana'; SELECT meta FROM cust WHERE name = 'Dana';
PREPARE st FROM 'SELECT name FROM cust WHERE born < ? ORDER BY born'; SET @d = '1980-01-01'; EXECUTE st USING @d; DEALLOCATE PREPARE st;
START TRANSACTION; DELETE FROM orders WHERE cust = 2; SELECT COUNT(*) FROM orders; ROLLBACK; SELECT COUNT(*) FROM orders;
CREATE VIEW big_spenders AS SELECT cust, SUM(amount) t FROM orders GROUP BY cust HAVING t > 6000; SELECT * FROM big_spenders ORDER BY cust;
EXPLAIN FORMAT=TREE SELECT * FROM cust WHERE city = 'Oslo';
SELECT 1/0, CAST('12abc' AS UNSIGNED); SHOW WARNINGS;
EOF
  m -e 'SELECT * FROM nope.t' 2>&1; m -e 'SELECT 1 +' 2>&1 | cut -c1-60
  stopd s; }
sc_tools() {
  srv s "$CV_PORT" --log-bin=binlog --server-id=1 --local-infile=ON
  m -e "CREATE DATABASE inv; CREATE TABLE inv.items (id INT PRIMARY KEY, name VARCHAR(40), price DECIMAL(8,2)); CREATE TABLE inv.tags (id INT, tag VARCHAR(10))"
  x mysqlimport -uroot --socket="$TMPDIR/s.sock" --local inv "$PWD/items.txt" 2>&1   # the table is named by the file
  m -e "INSERT INTO inv.tags VALUES (1, 'red'), (2, 'blue'); UPDATE inv.items SET price = price * 2 WHERE id % 1000 = 0; DELETE FROM inv.items WHERE id > 4990"
  m -e "SELECT COUNT(*), SUM(price) FROM inv.items"
  x mysqlshow -uroot --socket="$TMPDIR/s.sock" inv | tail -n +2; x mysqlshow -uroot --socket="$TMPDIR/s.sock" --count inv items | grep -E 'Rows|^\| id'
  x mysqlcheck -uroot --socket="$TMPDIR/s.sock" --check inv 2>&1 | sort -u; x mysqlcheck -uroot --socket="$TMPDIR/s.sock" --analyze inv 2>&1 | sort -u
  x mysqlcheck -uroot --socket="$TMPDIR/s.sock" --optimize inv 2>&1 | sort -u
  x mysqldump -uroot --socket="$TMPDIR/s.sock" --skip-dump-date --single-transaction --routines --databases inv > dump.sql
  grep -E '^(CREATE|INSERT)' dump.sql | cut -c1-80 | sort | uniq -c | sort -k2 | head; sha256sum < <(grep -v '^--' dump.sql | grep -v '^$') | cut -c1-16
  x mysqlpump -uroot --socket="$TMPDIR/s.sock" --skip-dump-rows --databases inv 2> /dev/null | grep -E '^CREATE' | sort
  m -e "DROP DATABASE inv"; m < dump.sql; m -e "SELECT COUNT(*), SUM(price) FROM inv.items; SELECT * FROM inv.tags"
  x mysqladmin -uroot --socket="$TMPDIR/s.sock" flush-logs; x mysqladmin -uroot --socket="$TMPDIR/s.sock" ping
  x mysqladmin -uroot --socket="$TMPDIR/s.sock" variables | grep -E '\| (version_comment|innodb_page_size|max_connections) ' | tr -s ' '
  x mysqlbinlog --base64-output=DECODE-ROWS -v "$TMPDIR/s/binlog.000001" | grep -E '^### (INSERT|UPDATE|DELETE)' | sort | uniq -c
  x mysqlbinlog "$TMPDIR/s/binlog.000001" | grep -ciE 'create database inv'
  rm -f dump.sql; stopd s; }
sc_tls_auth() {
  srv s "$CV_PORT" --require-secure-transport=ON
  m -e "CREATE USER app@'%' IDENTIFIED WITH caching_sha2_password BY 'S3cret!pw'; CREATE USER old@'%' IDENTIFIED WITH mysql_native_password BY 'oldpw';
        CREATE DATABASE appdb; GRANT SELECT, INSERT ON appdb.* TO app@'%'; CREATE TABLE appdb.t (v VARCHAR(20)); FLUSH PRIVILEGES"
  local T=(-h127.0.0.1 -P"$CV_PORT" --batch)
  x mysql "${T[@]}" -uapp -p'S3cret!pw' --ssl-mode=REQUIRED -e "INSERT INTO appdb.t VALUES ('over tls'); SELECT * FROM appdb.t; SHOW STATUS LIKE 'Ssl_version'" 2>&1 | grep -v 'Using a password'
  x mysql "${T[@]}" -uapp -p'S3cret!pw' --ssl-mode=DISABLED -e "SELECT 1" 2>&1 | grep -v 'Using a password' | cut -c1-90
  x mysql "${T[@]}" -uapp -p'wrong' -e "SELECT 1" 2>&1 | grep -v 'Using a password' | cut -c1-70
  x mysql "${T[@]}" -uold -poldpw -e "SELECT CURRENT_USER(); SHOW SESSION STATUS LIKE 'Ssl_version'" 2>&1 | grep -v 'Using a password'
  x mysql "${T[@]}" -uapp -p'S3cret!pw' -e "DROP TABLE appdb.t" 2>&1 | grep -v 'Using a password' | cut -c1-70
  m -e "SHOW GRANTS FOR app@'%'; SELECT user, plugin FROM mysql.user WHERE user IN ('app', 'old') ORDER BY user"
  stopd s; }
sc_replication() {
  local G=(--gtid-mode=ON --enforce-gtid-consistency=ON --log-bin=binlog)
  srv s "$CV_PORT" --server-id=1 "${G[@]}"; srv r "$CV_PORT2" --server-id=2 "${G[@]}" --super-read-only=ON
  m -e "CREATE USER repl@'127.0.0.1' IDENTIFIED WITH mysql_native_password BY 'replpw'; GRANT REPLICATION SLAVE ON *.* TO repl@'127.0.0.1'"
  local R=(mysql -uroot --socket="$TMPDIR/r.sock" --batch)
  x "${R[@]}" -e "CHANGE REPLICATION SOURCE TO SOURCE_HOST='127.0.0.1', SOURCE_PORT=$CV_PORT, SOURCE_USER='repl', SOURCE_PASSWORD='replpw', SOURCE_AUTO_POSITION=1; START REPLICA" 2>&1
  m -e "CREATE DATABASE rep; CREATE TABLE rep.t (id INT PRIMARY KEY, v VARCHAR(20)); INSERT INTO rep.t VALUES (1, 'one'), (2, 'two'), (3, 'three'); UPDATE rep.t SET v = 'TWO' WHERE id = 2; DELETE FROM rep.t WHERE id = 3"
  local i; for i in $(seq 1 100); do [ "$("${R[@]}" -N -e 'SELECT COUNT(*) FROM rep.t' 2> /dev/null)" = 2 ] && break; sleep 0.2; done
  x "${R[@]}" -e "SELECT * FROM rep.t ORDER BY id"
  x "${R[@]}" -e "SHOW REPLICA STATUS\G" | grep -E 'Replica_IO_Running:|Replica_SQL_Running:|Last_Errno|Auto_Position' | sed 's/^ *//'
  x "${R[@]}" -e "INSERT INTO rep.t VALUES (9, 'x')" 2>&1 | cut -c1-80
  x "${R[@]}" -e "STOP REPLICA"; stopd r s; }
sc_load() {
  srv s "$CV_PORT" --max-connections=200
  x mysqlslap -uroot --socket="$TMPDIR/s.sock" --concurrency=16 --iterations=3 --number-int-cols=3 --number-char-cols=3 \
    --auto-generate-sql --auto-generate-sql-load-type=mixed --number-of-queries=4000 --auto-generate-sql-add-autoincrement 2>&1 \
    | grep -oE 'Running for engine [a-z]+|Number of clients running queries: [0-9]+|Average number of queries per client: [0-9]+'
  local i j pids=(); m -e "CREATE DATABASE l; CREATE TABLE l.c (k INT PRIMARY KEY, n INT)"
  for i in $(seq 1 8); do ( for j in $(seq 1 100); do echo "INSERT INTO l.c VALUES ($((i * 1000 + j)), $j) ON DUPLICATE KEY UPDATE n = n + 1;"; done | x mysql -uroot --socket="$TMPDIR/s.sock" ) & pids+=($!); done; wait "${pids[@]}"   # not mysqld
  m -e "SELECT COUNT(*), SUM(n) FROM l.c"; stopd s; }
