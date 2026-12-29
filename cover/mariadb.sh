# SPDX-License-Identifier: BSD-2-Clause
# cover/mariadb.sh -- MariaDB 10.11 (Ubuntu's mariadb-server 1:10.11.14, from the .deb extracted in root/: apt cannot
# install it next to MySQL, since both packages ship /usr/bin/mysql*, /etc/mysql and /var/lib/mysql; the programs use
# only system libraries). InnoDB, Aria and MyISAM; SQL with JSON_TABLE, recursive CTEs, window functions, sequences,
# system-versioned tables, PCRE2 regular expressions, full-text search, INET6/UUID types, RETURNING, INTERSECT/EXCEPT;
# stored procedures, triggers and events; the tools mariadb-dump, -import, -check, -admin, -show and -binlog; TLS
# connections, the ed25519 and simple_password_check plugins, roles, data-at-rest encryption (file_key_management);
# GTID replication with semi-sync to a replica; concurrent load with mariadb-slap and parallel clients. Every path
# the server would take from its compiled-in defaults (/usr/lib/mysql/plugin, /usr/share/mysql: MySQL's on this
# machine) is given into root/. The data directory is made once (mariadb-install-db, original) outside the work
# tree; each scenario starts from a copy in $TMPDIR. mariadbd and the clients run protected.
R=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/root
MB=$R/usr/bin MDD=$R/usr/sbin/mariadbd
CV_PROGS=($MDD $MB/mariadb $MB/mariadb-dump $MB/mariadb-admin $MB/mariadb-check $MB/mariadb-import $MB/mariadb-show
          $MB/mariadb-binlog $MB/mariadb-slap)
CV_MANIFESTS=("$R/usr/lib/mysql/plugin/*.so" "$R/usr/lib/x86_64-linux-gnu/libmariadb3/plugin/*.so")
CV_TIMEOUT=900

cv_setup() {
  local D=$CV_W/mariadb-init; rm -rf "$D"
  $MB/mariadb-install-db --no-defaults --basedir="$R/usr" --datadir="$D" --auth-root-authentication-method=normal --skip-test-db \
    --skip-name-resolve --user="$(id -un)" > "$CV_W/mariadb-init.log" 2>&1 || { tail -5 "$CV_W/mariadb-init.log"; return 1; }
  echo "$D" > datadir.path
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 3650 -subj /CN=bce-mdb-ca 2> /dev/null
  openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj /CN=localhost 2> /dev/null
  printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > srv.ext
  openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -set_serial 1 -out srv.pem -days 3650 -extfile srv.ext 2> /dev/null; rm -f srv.csr srv.ext
  printf '1;%s\n2;%s\n' "$(printf '%064d' 1)" "$(printf 'a%063d' 2)" > keys.txt
  seq 1 5000 | awk '{printf "%d\tname%d\t%d.%02d\n", $1, $1, $1 % 997, $1 % 100}' > items.txt
  printf '1\tMariaDB Tutorial\tDBMS stands for DataBase management system\n2\tHow To Use MariaDB Well\tAfter you went through a tutorial\n3\tOptimizing MariaDB\tIn this tutorial we show how to optimize queries\n4\tSecurity\tWhen configured properly MariaDB is secure\n' > ft.txt
}
srv() {   # name port [extra args] -> a protected mariadbd on a copy of the initialized data directory
  local n=$1 p=$2; shift 2; rm -rf "$TMPDIR/$n"; cp -a "$(cat datadir.path)" "$TMPDIR/$n"
  xb $MDD --no-defaults --basedir="$R/usr" --plugin-dir="$R/usr/lib/mysql/plugin" --lc-messages-dir="$R/usr/share/mysql" \
    --character-sets-dir="$R/usr/share/mysql/charsets" --datadir="$TMPDIR/$n" --port="$p" --bind-address=127.0.0.1 \
    --socket="$TMPDIR/$n.sock" --log-error="$TMPDIR/$n.err" --pid-file="$TMPDIR/$n.pid" --tmpdir="$TMPDIR" --secure-file-priv="$PWD" \
    --skip-name-resolve --default-time-zone=+00:00 --innodb-buffer-pool-size=64M --innodb-log-file-size=16M --performance-schema=OFF "$@"
  eval "MP_$n=\$!"; cv_wait_port "$p" 600 || tail -5 "$TMPDIR/$n.err"; cv_wait_file "$TMPDIR/$n.sock" 600; }   # the clients use the socket, made after the port
stopd() { local n; for n in "$@"; do $MB/mariadb-admin --character-sets-dir="$R/usr/share/mysql/charsets" -uroot --socket="$TMPDIR/$n.sock" shutdown 2> /dev/null; eval "cv_exit \$MP_$n 60"; done; }
cl() { local prog=$1 n=$2; shift 2; x "$MB/$prog" --no-defaults -uroot --socket="$TMPDIR/$n.sock" --plugin-dir="$R/usr/lib/x86_64-linux-gnu/libmariadb3/plugin" \
    --character-sets-dir="$R/usr/share/mysql/charsets" "$@"; }   # its own charsets: /usr/share/mysql's are MySQL's
m() { local n=$1; shift; cl mariadb "$n" --batch "$@" 2>&1; }   # the protected client, errors shown inline

sc_sql() {
  srv s "$CV_PORT"
  sed "s#@W@#$PWD#g" <<'EOF' | m s --force
CREATE DATABASE shop CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_520_ci; USE shop;
CREATE TABLE cust (id INT PRIMARY KEY AUTO_INCREMENT, name VARCHAR(64), city VARCHAR(32), born DATE, meta JSON CHECK (JSON_VALID(meta)), ip INET6, u UUID, INDEX (city)) ENGINE=InnoDB;
INSERT INTO cust (name, city, born, meta, ip, u) VALUES ('Ann', 'Oslo', '1980-02-29', '{"tags": ["a", "b"], "vip": true}', '2001:db8::1', '123e4567-e89b-12d3-a456-426614174000'),
  ('Bob', 'Lima', '1975-07-04', '{"tags": [], "vip": false}', '::ffff:10.0.0.7', NULL), ('Çelik', 'İzmir', '1990-12-31', '{"tags": ["c"], "score": 9.5}', NULL, NULL),
  ('Dörte', 'Köln', '2001-01-01', '{"tags": ["a"], "addr": {"zip": "50667"}}', '::ffff:1.2.3.4', NULL) RETURNING id, name;
CREATE TABLE item (id INT PRIMARY KEY, name VARCHAR(32), price DECIMAL(8,2)) ENGINE=Aria;
LOAD DATA INFILE '@W@/items.txt' INTO TABLE item;
CREATE TABLE ord (id INT AUTO_INCREMENT PRIMARY KEY, cust INT, item INT, qty INT, FOREIGN KEY (cust) REFERENCES cust (id)) ENGINE=InnoDB;
INSERT INTO ord (cust, item, qty) SELECT 1 + seq % 4, 1 + (seq * 37) % 5000, 1 + seq % 5 FROM seq_1_to_2000;
SELECT c.name, COUNT(*), SUM(o.qty * i.price) FROM cust c JOIN ord o ON o.cust = c.id JOIN item i ON i.id = o.item GROUP BY c.name ORDER BY c.name;
SELECT name, city, ip, u FROM cust ORDER BY name;
WITH RECURSIVE fib(n, a, b) AS (SELECT 1, CAST(0 AS DECIMAL(30)), CAST(1 AS DECIMAL(30)) UNION ALL SELECT n + 1, b, a + b FROM fib WHERE n < 80) SELECT n, a FROM fib WHERE n % 20 = 0;
SELECT cust, qty, SUM(qty) OVER w, RANK() OVER (PARTITION BY cust ORDER BY qty DESC, id), LAG(qty) OVER w, NTILE(3) OVER w FROM ord WINDOW w AS (PARTITION BY cust ORDER BY id) ORDER BY id LIMIT 8;
SELECT j.* FROM cust, JSON_TABLE(meta, '$.tags[*]' COLUMNS (n FOR ORDINALITY, tag VARCHAR(8) PATH '$')) j ORDER BY cust.id, n;
SELECT name, JSON_EXTRACT(meta, '$.addr.zip'), JSON_LENGTH(meta, '$.tags'), JSON_CONTAINS(meta, '"a"', '$.tags') FROM cust ORDER BY id;
SELECT JSON_DETAILED(JSON_OBJECT('n', COUNT(*), 'names', JSON_ARRAYAGG(name ORDER BY name))) FROM cust;
CREATE SEQUENCE s START WITH 100 INCREMENT BY 5 CACHE 10; SELECT NEXTVAL(s), NEXTVAL(s), LASTVAL(s); SELECT SETVAL(s, 500), NEXTVAL(s);
CREATE TABLE price_hist (id INT PRIMARY KEY, price DECIMAL(8,2)) WITH SYSTEM VERSIONING;
INSERT INTO price_hist VALUES (1, 10), (2, 20); UPDATE price_hist SET price = price * 2; UPDATE price_hist SET price = price + 1 WHERE id = 1; DELETE FROM price_hist WHERE id = 2;
SELECT id, price, row_end = TIMESTAMP'2038-01-19 03:14:07.999999' AS current FROM price_hist FOR SYSTEM_TIME ALL ORDER BY id, price;
SELECT REGEXP_REPLACE('2026-12-28 and 2027-01-01', '(\\d{4})-(\\d\\d)-(\\d\\d)', '\\3/\\2/\\1'), REGEXP_SUBSTR('a1b22c333', '[0-9]{3}'), 'Ünïcode' REGEXP '^\\p{Lu}\\p{Ll}+$';
CREATE TABLE doc (id INT PRIMARY KEY, title VARCHAR(64), body TEXT, FULLTEXT (title, body)) ENGINE=InnoDB;
LOAD DATA INFILE '@W@/ft.txt' INTO TABLE doc;
SELECT id, title FROM doc WHERE MATCH (title, body) AGAINST ('tutorial' IN NATURAL LANGUAGE MODE) ORDER BY id;
SELECT id FROM doc WHERE MATCH (title, body) AGAINST ('+MariaDB -secure' IN BOOLEAN MODE) ORDER BY id;
SELECT id FROM item WHERE id < 10 INTERSECT SELECT item FROM ord EXCEPT SELECT 3 ORDER BY 1;
DELIMITER //
CREATE PROCEDURE fact(IN n INT, OUT r DECIMAL(40)) BEGIN DECLARE i INT DEFAULT 1; SET r = 1; WHILE i <= n DO SET r = r * i; SET i = i + 1; END WHILE; END //
CREATE TABLE audit (n INT AUTO_INCREMENT PRIMARY KEY, what VARCHAR(64)) ENGINE=MyISAM //
CREATE TRIGGER t AFTER UPDATE ON cust FOR EACH ROW INSERT INTO audit (what) VALUES (CONCAT(OLD.name, ' -> ', NEW.name)) //
CREATE FUNCTION greet(s VARCHAR(20)) RETURNS VARCHAR(40) DETERMINISTIC RETURN CONCAT('hello, ', s) //
DELIMITER ;
CALL fact(30, @r); SELECT @r, greet('world');
UPDATE cust SET name = UPPER(name) WHERE id <= 2; SELECT * FROM audit ORDER BY n;
SELECT 1/0, CAST('abc' AS INT), 2 DIV 0; SHOW WARNINGS;
SELECT * FROM nosuch; INSERT INTO ord (cust) VALUES (99);
SELECT MD5(GROUP_CONCAT(name, price ORDER BY id)) FROM item;
EOF
  stopd s; }
sc_tools() {
  srv s "$CV_PORT" --log-bin="$TMPDIR/s-bin" --server-id=1 --binlog-format=ROW
  m s <<'EOF'
CREATE DATABASE shop; USE shop;
CREATE TABLE item (id INT PRIMARY KEY, name VARCHAR(32), price DECIMAL(8,2)) ENGINE=InnoDB;
CREATE TABLE note (id INT AUTO_INCREMENT PRIMARY KEY, item INT, body TEXT, bin BLOB) ENGINE=InnoDB;
CREATE VIEW cheap AS SELECT id, name FROM item WHERE price < 10;
INSERT INTO item SELECT seq, CONCAT('n', seq), (seq % 997) / 7 FROM seq_1_to_3000;
INSERT INTO note (item, body, bin) SELECT seq, CONCAT(REPEAT('é', seq % 5), '\ttab\nline'), UNHEX(MD5(seq)) FROM seq_1_to_500;
EOF
  local dig="SELECT MD5(CONCAT((SELECT MD5(GROUP_CONCAT(id, name, price ORDER BY id SEPARATOR ',')) FROM item), (SELECT MD5(GROUP_CONCAT(id, item, body, HEX(bin) ORDER BY id)) FROM note), (SELECT COUNT(*) FROM cheap)))"
  m s -N -D shop -e "SET SESSION group_concat_max_len = 10000000; $dig"
  step "mariadb-dump and back"
  cl mariadb-dump s --single-transaction --routines --triggers --skip-dump-date --databases shop > "$TMPDIR/shop.sql"; echo "dump: $?"
  grep -cE '^(CREATE TABLE|INSERT INTO|/\*!50001 CREATE)' "$TMPDIR/shop.sql"
  sed 's/`shop`/`shop2`/g' "$TMPDIR/shop.sql" | m s; m s -N -D shop2 -e "SET SESSION group_concat_max_len = 10000000; $dig"
  step "mariadb-dump --tab, mariadb-import"
  mkdir -p tab; cl mariadb-dump s --tab="$PWD/tab" --skip-dump-date shop item; ls tab; m s -e 'CREATE DATABASE shop3; CREATE TABLE shop3.item LIKE shop.item'
  cl mariadb-import s --local shop3 "$PWD/tab/item.txt" 2>&1 | sed 's/^[^:]*: //'; m s -N -e 'SELECT COUNT(*), SUM(price) FROM shop3.item'
  step "mariadb-check, mariadb-show, mariadb-admin"
  cl mariadb-check s --databases shop shop2 --check 2>&1 | sort; cl mariadb-check s --databases shop --analyze 2>&1 | sort
  cl mariadb-show s shop 2>&1; cl mariadb-show s shop item 2>&1 | awk -F'|' 'NF > 3 {print $2 $3}'
  cl mariadb-admin s ping; cl mariadb-admin s create shop4; cl mariadb-admin s -f drop shop4 | tail -1
  cl mariadb-admin s variables 2>&1 | grep -E '\| (version_comment|have_ssl|innodb_page_size|log_bin) ' | tr -s ' '
  step "mariadb-binlog of the binary log"
  m s -e 'FLUSH BINARY LOGS'
  cl mariadb-binlog s --base64-output=DECODE-ROWS -v "$TMPDIR/s-bin.000001" 2>&1 | grep -E '^### (INSERT|UPDATE|DELETE)' | awk '{print $2, $4}' | sort | uniq -c
  cl mariadb-binlog s "$TMPDIR/s-bin.000001" 2>&1 | grep -cE '^(CREATE|create) '
  stopd s; }
sc_tls_auth() {
  srv s "$CV_PORT" --ssl-cert="$PWD/srv.pem" --ssl-key="$PWD/srv.key" --ssl-ca="$PWD/ca.pem" --plugin-load-add=file_key_management \
    --file-key-management-filename="$PWD/keys.txt" --innodb-encrypt-tables=ON --innodb-encrypt-log=ON --encrypt-tmp-files=ON
  m s --force <<'EOF'
INSTALL SONAME 'auth_ed25519'; INSTALL SONAME 'simple_password_check';
SELECT plugin_name, plugin_status FROM information_schema.plugins WHERE plugin_name IN ('ed25519', 'simple_password_check', 'file_key_management') ORDER BY 1;
CREATE USER ed@'%' IDENTIFIED VIA ed25519 USING PASSWORD('Ed-25519-pass!');
CREATE USER tls@'%' IDENTIFIED BY 'Tls-pass-123!' REQUIRE SSL;
CREATE ROLE reader; CREATE DATABASE sec; GRANT SELECT ON sec.* TO reader; GRANT reader TO ed@'%', tls@'%';
CREATE TABLE sec.t (id INT PRIMARY KEY, s VARCHAR(20)) ENCRYPTED=YES ENCRYPTION_KEY_ID=2; INSERT INTO sec.t VALUES (1, 'secret-one'), (2, 'secret-two');
SELECT NAME, ENCRYPTION_SCHEME, CURRENT_KEY_ID FROM information_schema.innodb_tablespaces_encryption WHERE NAME = 'sec/t';
FLUSH TABLES sec.t FOR EXPORT; UNLOCK TABLES;
CREATE USER weak@'%' IDENTIFIED BY 'abc';
EOF
  grep -c 'secret-one' "$TMPDIR/s/sec/t.ibd"   # flushed for export: encrypted on disk, so no match
  local T=(--host=127.0.0.1 --port="$CV_PORT" --protocol=tcp)
  step "TLS"
  cl mariadb s "${T[@]}" -utls -p'Tls-pass-123!' --ssl --ssl-ca="$PWD/ca.pem" --ssl-verify-server-cert -N -e "SET ROLE reader; SELECT CURRENT_ROLE(), COUNT(*) FROM sec.t; SHOW SESSION STATUS LIKE 'Ssl_version'" 2>&1
  cl mariadb s "${T[@]}" -utls -p'Tls-pass-123!' --skip-ssl -N -e 'SELECT 1' 2>&1 | sed 's/ (using password: YES)//'
  step "ed25519, roles"
  cl mariadb s "${T[@]}" -ued -p'Ed-25519-pass!' -N -e "SELECT CURRENT_USER(); SELECT * FROM sec.t" 2>&1
  cl mariadb s "${T[@]}" -ued -p'Ed-25519-pass!' -N -e "SET ROLE reader; SELECT * FROM sec.t; INSERT INTO sec.t VALUES (3, 'x')" 2>&1
  cl mariadb s "${T[@]}" -ued -p'wrong' -N -e 'SELECT 1' 2>&1 | sed 's/ (using password: YES)//'
  stopd s; }
sc_replication() {
  local P=$CV_PORT S=$CV_PORT2 i
  srv pri $P --log-bin="$TMPDIR/pri-bin" --server-id=1 --gtid-domain-id=0 --binlog-format=ROW --rpl-semi-sync-master-enabled=ON --rpl-semi-sync-master-timeout=30000 \
    --rpl-semi-sync-master-wait-no-slave=OFF   # else every commit before the replica connects waits out the timeout
  srv rep $S --log-bin="$TMPDIR/rep-bin" --server-id=2 --log-slave-updates --read-only --rpl-semi-sync-slave-enabled=ON
  m pri <<'EOF'
CREATE USER repl@'127.0.0.1' IDENTIFIED BY 'replpw'; GRANT REPLICATION SLAVE ON *.* TO repl@'127.0.0.1';
EOF
  m rep -e "CHANGE MASTER TO MASTER_HOST='127.0.0.1', MASTER_PORT=$P, MASTER_USER='repl', MASTER_PASSWORD='replpw', MASTER_USE_GTID=slave_pos; START SLAVE"
  for i in $(seq 1 300); do [ "$(m pri -N -e "SHOW STATUS LIKE 'Rpl_semi_sync_master_clients'" | cut -f2)" = 1 ] && break; sleep 0.1; done   # semi-sync from here on
  m pri <<'EOF'
CREATE DATABASE app; USE app;
CREATE TABLE kv (k INT PRIMARY KEY, v VARCHAR(40), d JSON) ENGINE=InnoDB;
INSERT INTO kv SELECT seq, CONCAT('v', seq), JSON_OBJECT('k', seq) FROM seq_1_to_2000;
UPDATE kv SET v = CONCAT(v, '+') WHERE k % 10 = 0; DELETE FROM kv WHERE k <= 5;
CREATE TABLE log (id INT AUTO_INCREMENT PRIMARY KEY, msg TEXT) ENGINE=Aria; INSERT INTO log (msg) VALUES ('one'), ('two');
EOF
  local g; g=$(m pri -N -e 'SELECT @@gtid_binlog_pos')
  m rep -N -e "SELECT MASTER_GTID_WAIT('$g', 60)"
  m pri -N -e 'CHECKSUM TABLE app.kv, app.log' | awk '{print $1, $2}'; m rep -N -e 'CHECKSUM TABLE app.kv, app.log' | awk '{print $1, $2}'
  m rep -N -e "SELECT @@gtid_slave_pos = '$g'"
  m rep -e 'SHOW SLAVE STATUS\G' | grep -E '^ +(Slave_IO_Running|Slave_SQL_Running|Last_SQL_Errno|Using_Gtid):' | tr -s ' '
  m pri -N -e "SHOW STATUS WHERE Variable_name IN ('Rpl_semi_sync_master_status', 'Rpl_semi_sync_master_clients')"
  m pri -N -e "SHOW STATUS LIKE 'Rpl_semi_sync_master_yes_tx'" | awk '$2 > 0 {print $1, "> 0"}'
  m rep -N -e 'SELECT @@read_only, @@server_id'
  m rep -e 'STOP SLAVE'
  stopd rep pri; }
sc_load() {
  srv s "$CV_PORT" --max-connections=200
  m s <<'EOF'
CREATE DATABASE ld; USE ld;
CREATE TABLE acct (id INT PRIMARY KEY, bal BIGINT NOT NULL) ENGINE=InnoDB; INSERT INTO acct SELECT seq, 1000 FROM seq_1_to_100;
CREATE TABLE ev (id INT AUTO_INCREMENT PRIMARY KEY, c INT, n INT, INDEX (c)) ENGINE=InnoDB;
EOF
  step "8 clients x 200 transactions (transfers between two accounts, one statement each: rows locked in key order)"
  local c pids=()
  for c in $(seq 1 8); do
    { local i; for i in $(seq 1 200); do a=$(( (c * 7919 + i * 104729) % 100 + 1 )); b=$(( (c * 31 + i * 17) % 100 + 1 )); [ $a = $b ] && b=$(( b % 100 + 1 ))
        printf 'START TRANSACTION; UPDATE acct SET bal = bal + CASE id WHEN %d THEN -%d ELSE %d END WHERE id IN (%d, %d); INSERT INTO ev (c, n) VALUES (%d, %d); COMMIT;\n' $a $i $i $a $b $c $i; done
    } | m s -D ld --force > "$TMPDIR/client$c.out" & pids+=($!); done
  wait "${pids[@]}"
  m s -N -D ld -e "SELECT SUM(bal), COUNT(*), MIN(bal) <> MAX(bal) FROM acct; SELECT COUNT(*), COUNT(DISTINCT c) FROM ev; SELECT COUNT(*) FROM ev e WHERE NOT EXISTS (SELECT 1 FROM ev f WHERE f.c = e.c AND f.n = e.n AND f.id <> e.id)"
  cat "$TMPDIR"/client*.out | sort | uniq -c
  step "mariadb-slap"
  cl mariadb-slap s --create-schema=slap --delimiter=';' --concurrency=8 --iterations=2 --number-of-queries=800 \
     --create="CREATE TABLE t (id INT AUTO_INCREMENT PRIMARY KEY, v INT) ENGINE=InnoDB; INSERT INTO t (v) VALUES (1), (2), (3)" \
     --query="INSERT INTO t (v) VALUES (7); SELECT COUNT(*) FROM t; UPDATE t SET v = v + 1 WHERE id = 1" 2>&1 \
     | grep -v 'seconds'
  stopd s; }
