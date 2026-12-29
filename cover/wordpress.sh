# SPDX-License-Identifier: BSD-2-Clause
# cover/wordpress.sh -- WordPress 6.4 (Ubuntu's wordpress, the twentytwentyfour block theme) on the classic LAMP
# stack, every part protected: Apache 2.4 (prefork) with mod_php 8.3 (opcache; gd, imagick, intl, mbstring, xml,
# zip, curl as the official WordPress image has them) and MySQL 8.0. The site is installed over HTTP, then: block
# theme pages, login with cookies, the dashboard and editors, XML-RPC (posts, categories, an image upload resized
# by imagick), the REST API, comments, search and feeds. The application tree is a copy in $TMPDIR with its own
# wp-config.php (fixed salts, cron and updates off, no outside HTTP). PHP's JIT engines (PCRE2, opcache) are opted in
# for apache2 as deployed (CV_JIT).
CV_PROGS=(/usr/sbin/apache2 /usr/sbin/mysqld)
CV_MANIFESTS=("/usr/lib/apache2/modules/*.so" "/usr/lib/php/20230831/*.so" "/usr/lib/mysql/plugin/*.so")
CV_JIT=("/usr/sbin/apache2:")
CV_TIMEOUT=900

cv_setup() {
  local D=$CV_W/wp-mysql-init; rm -rf "$D"
  /usr/sbin/mysqld --no-defaults --initialize-insecure --datadir="$D" --basedir=/usr --innodb-redo-log-capacity=16M \
    --log-error="$CV_W/wp-mysql-init.log" || { tail -5 "$CV_W/wp-mysql-init.log"; return 1; }
  echo "$D" > datadir.path
  convert -size 1600x1200 plasma:fractal -seed 7 photo.jpg 2> /dev/null || convert -size 1600x1200 gradient:red-blue photo.jpg
}
mysql_up() {
  rm -rf "$TMPDIR/db"; cp -a "$(cat datadir.path)" "$TMPDIR/db"
  xb /usr/sbin/mysqld --no-defaults --datadir="$TMPDIR/db" --basedir=/usr --port="$CV_PORT2" --bind-address=127.0.0.1 --socket="$TMPDIR/db.sock" \
    --mysqlx=OFF --log-error="$TMPDIR/db.err" --pid-file="$TMPDIR/db.pid" --innodb-redo-log-capacity=16M --tmpdir="$TMPDIR" \
    --performance-schema=OFF --innodb-buffer-pool-size=64M --default-time-zone=+00:00
  DBP=$!; cv_wait_port "$CV_PORT2" 600
  mysql -uroot --socket="$TMPDIR/db.sock" -e "CREATE DATABASE wp; CREATE USER wp@'127.0.0.1' IDENTIFIED BY 'wppass'; GRANT ALL ON wp.* TO wp@'127.0.0.1'"; }
site() {   # the application copy and its config
  rm -rf "$TMPDIR/wp"; cp -a /usr/share/wordpress "$TMPDIR/wp"; rm -f "$TMPDIR/wp/.htaccess"
  local s; s=$(printf "define('%s', 'bce-fixed-salt-%s');\n" AUTH_KEY 1 SECURE_AUTH_KEY 2 LOGGED_IN_KEY 3 NONCE_KEY 4 AUTH_SALT 5 SECURE_AUTH_SALT 6 LOGGED_IN_SALT 7 NONCE_SALT 8)
  cat > "$TMPDIR/wp/wp-config.php" <<EOF
<?php
define('DB_NAME', 'wp'); define('DB_USER', 'wp'); define('DB_PASSWORD', 'wppass'); define('DB_HOST', '127.0.0.1:$CV_PORT2');
define('DB_CHARSET', 'utf8mb4'); define('DB_COLLATE', '');
$s
\$table_prefix = 'wp_';
define('WP_HOME', 'http://127.0.0.1:$CV_PORT'); define('WP_SITEURL', 'http://127.0.0.1:$CV_PORT');
define('WP_CONTENT_DIR', __DIR__ . '/wp-content'); define('WP_CONTENT_URL', 'http://127.0.0.1:$CV_PORT/wp-content');
define('DISABLE_WP_CRON', true); define('AUTOMATIC_UPDATER_DISABLED', true); define('WP_HTTP_BLOCK_EXTERNAL', true);
define('FS_METHOD', 'direct'); define('WP_DEBUG', false); define('WP_ENVIRONMENT_TYPE', 'local');
if (!defined('ABSPATH')) define('ABSPATH', __DIR__ . '/');
require_once ABSPATH . 'wp-settings.php';
EOF
  local M=/usr/lib/apache2/modules m
  { for m in mpm_prefork authz_core dir mime rewrite alias env setenvif headers deflate filter; do echo "LoadModule ${m}_module $M/mod_$m.so"; done
    cat <<EOF
LoadModule php_module $M/libphp8.3.so
ServerName 127.0.0.1
Listen 127.0.0.1:$CV_PORT
PidFile $TMPDIR/apache.pid
DefaultRuntimeDir $TMPDIR
Mutex file:$TMPDIR default
ErrorLog $TMPDIR/apache-error.log
LogFormat "%m %U%q %>s" bce
CustomLog $TMPDIR/access.log bce
TypesConfig /etc/mime.types
StartServers 2
MinSpareServers 2
MaxSpareServers 4
MaxRequestWorkers 8
DocumentRoot $TMPDIR/wp
DirectoryIndex index.php index.html
<Directory $TMPDIR/wp>
  AllowOverride None
  Require all granted
</Directory>
<FilesMatch "\.php$">
  SetHandler application/x-httpd-php
</FilesMatch>
AddOutputFilterByType DEFLATE text/html application/json
EOF
  } > "$TMPDIR/httpd.conf"; }
up() { mysql_up; site; xb /usr/sbin/apache2 -f "$TMPDIR/httpd.conf" -DFOREGROUND; AP=$!; cv_wait_port "$CV_PORT"; }
down() { cv_stop "$AP"; mysqladmin -uroot --socket="$TMPDIR/db.sock" shutdown 2> /dev/null; cv_exit "$DBP" 60; }
U() { echo "http://127.0.0.1:$CV_PORT$1"; }
J=$TMPDIR/jar
get() { curl -sS -b "$J" -c "$J" -o "$TMPDIR/page" -w '%{http_code}\n' "$@"; }   # status, the body in $TMPDIR/page
title() { grep -o '<title>[^<]*</title>' "$TMPDIR/page" | head -1 | sed 's/&#8211;/-/; s/&rsaquo;/>/'; }
py() { python3 -I -c "$1" < "$TMPDIR/page"; }
install() {
  get "$(U /wp-admin/install.php?step=2)" --data-urlencode 'weblog_title=bce site' -d 'user_name=admin' -d 'admin_password=Adm1n-pass-bce' \
      -d 'admin_password2=Adm1n-pass-bce' -d 'pw_weak=1' -d 'admin_email=admin@example.invalid' -d 'blog_public=0' -d 'language='
  grep -oE '<h1>[^<]*</h1>' "$TMPDIR/page"; }
login() {
  curl -sS -c "$J" -o /dev/null "$(U /wp-login.php)"
  curl -sS -b "$J" -c "$J" -o /dev/null -w '%{http_code} %{redirect_url}\n' -d 'log=admin' -d 'pwd=Adm1n-pass-bce' -d 'testcookie=1' \
       -d 'redirect_to='"$(U /wp-admin/)" "$(U /wp-login.php)" | sed "s#127.0.0.1:$CV_PORT#HOST#"; }
rpc() {   # method params-xml -> the response, fault or values
  curl -sS -o "$TMPDIR/page" -H 'Content-Type: text/xml' --data-binary @- "$(U /xmlrpc.php)" <<EOF
<?xml version="1.0"?><methodCall><methodName>$1</methodName><params><param><value><int>1</int></value></param>
<param><value><string>admin</string></value></param><param><value><string>Adm1n-pass-bce</string></value></param>$2</params></methodCall>
EOF
  py 'import sys, xmlrpc.client as x
VARY = {"post_date", "post_date_gmt", "post_modified", "post_modified_gmt", "date_created_gmt", "dateCreated", "date_modified",
        "date_modified_gmt", "date_created", "guid", "link", "url", "file", "thumbnail", "metadata", "post_thumbnail", "attachment_id"}
try: r = x.loads(sys.stdin.read())[0][0]
except x.Fault as f: print("fault", f.faultCode, f.faultString); sys.exit()
def show(v, ind):
    if isinstance(v, dict):
        for k in sorted(v):
            if k in VARY: print(ind + k, "= (varies)")
            elif isinstance(v[k], (dict, list)): print(ind + k, "="); show(v[k], ind + "  ")
            else: print(ind + k, "=", v[k])
    elif isinstance(v, list): [show(i, ind + "  ") for i in v]
    else: print(ind + str(v))
show(r, "")'; }

sc_install_browse() {
  up; install; get "$(U /)"; title
  grep -oE 'wp-block-[a-z-]+' "$TMPDIR/page" | sort -u | head -15; grep -c 'Hello world!' "$TMPDIR/page"
  get "$(U '/?p=1')"; title; get "$(U '/?page_id=2')"; title; get "$(U '/?s=hello')"; title; grep -c 'Hello world' "$TMPDIR/page"
  get "$(U '/?p=999')"; title; get "$(U '/?feed=rss2')"; grep -oE '<title>[^<]*</title>' "$TMPDIR/page"
  get "$(U '/?author=1')"; title; get "$(U '/?cat=1')"; title; get "$(U /wp-login.php)"; title
  get "$(U /wp-includes/css/dist/block-library/style.min.css)"; sha256sum < "$TMPDIR/page" | cut -c1-16
  down; }
sc_admin() {
  up; install > /dev/null; login
  local p; for p in / index.php edit.php post-new.php upload.php edit.php?post_type=page users.php options-general.php plugins.php themes.php site-health.php tools.php; do
    echo "$p $(get "$(U "/wp-admin/$p")") $(title)"; done
  get "$(U /wp-admin/options-general.php)"; local n; n=$(grep -oE 'name="_wpnonce" value="[0-9a-f]+"' "$TMPDIR/page" | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
  get "$(U /wp-admin/options.php)" -d option_page=general -d action=update -d "_wpnonce=$n" --data-urlencode 'blogname=Renamed by bce' \
      --data-urlencode 'blogdescription=A tagline' -d 'admin_email=admin@example.invalid' -d 'timezone_string=UTC' -d 'date_format=Y-m-d' -d 'time_format=H:i' -d 'start_of_week=1' -d 'WPLANG='
  get "$(U /)"; title
  curl -sS -o /dev/null -w '%{http_code}\n' "$(U /wp-admin/)"; get "$(U /wp-login.php?action=logout)" > /dev/null
  down; }
sc_xmlrpc_media() {
  up; install > /dev/null
  rpc wp.getUsersBlogs | grep -E 'blogName|isAdmin|xmlrpc'
  rpc wp.newTerm '<param><value><struct><member><name>name</name><value>News</value></member><member><name>taxonomy</name><value>category</value></member></struct></value></param>'
  local id; id=$(rpc wp.newPost '<param><value><struct><member><name>post_title</name><value>From XML-RPC</value></member><member><name>post_status</name><value>publish</value></member>
<member><name>post_content</name><value>&lt;!-- wp:paragraph --&gt;&lt;p&gt;Body with &lt;strong&gt;markup&lt;/strong&gt; and ünïcödé.&lt;/p&gt;&lt;!-- /wp:paragraph --&gt;</value></member>
<member><name>terms_names</name><value><struct><member><name>category</name><value><array><data><value>News</value></data></array></value></member>
<member><name>post_tag</name><value><array><data><value>bce</value><value>cfi</value></data></array></value></member></struct></value></member></struct></value></param>'); echo "new post: ${id:+an id}"
  rpc wp.getPost "<param><value><int>$id</int></value></param>" | grep -E '^(post_title|post_status|post_type|post_name|post_content) ='
  rpc wp.getPost '<param><value><int>999</int></value></param>'
  step "image upload: resized by imagick"
  curl -sS -o "$TMPDIR/page" -H 'Content-Type: text/xml' --data-binary @- "$(U /xmlrpc.php)" <<EOF
<?xml version="1.0"?><methodCall><methodName>wp.uploadFile</methodName><params><param><value><int>1</int></value></param>
<param><value><string>admin</string></value></param><param><value><string>Adm1n-pass-bce</string></value></param>
<param><value><struct><member><name>name</name><value>photo.jpg</value></member><member><name>type</name><value>image/jpeg</value></member>
<member><name>bits</name><value><base64>$(base64 -w0 photo.jpg)</base64></value></member></struct></value></param></params></methodCall>
EOF
  py 'import sys, xmlrpc.client as x; r = x.loads(sys.stdin.read())[0][0]; print(r["type"], r["title"])'
  find "$TMPDIR/wp/wp-content/uploads" -name 'photo*' -printf '%f\n' | sort; identify -format '%f %wx%h\n' $(find "$TMPDIR/wp/wp-content/uploads" -name 'photo*' | sort)
  rpc wp.getMediaLibrary '<param><value><struct></struct></value></param>' | grep -E '^ *(title|type|caption) ='
  rpc wp.getPosts '<param><value><struct><member><name>post_type</name><value>post</value></member></struct></value></param>' | grep -E 'post_title =' | sort   # same second: either order
  rpc wp.deletePost '<param><value><int>1</int></value></param>'
  down; }
sc_rest_comments() {
  up; install > /dev/null
  get "$(U '/?rest_route=/')"; py 'import json, sys; d = json.load(sys.stdin); print(d["name"], sorted(d["namespaces"]))'
  get "$(U '/?rest_route=/wp/v2/posts')"; py 'import json, sys; [print(p["id"], p["title"]["rendered"], p["status"], p["comment_status"]) for p in json.load(sys.stdin)]'
  get "$(U '/?rest_route=/wp/v2/types')"; py 'import json, sys; print(sorted(json.load(sys.stdin)))'
  get "$(U '/?rest_route=/wp/v2/posts')" -X POST -d title=x; py 'import json, sys; d = json.load(sys.stdin); print(d["code"], d["data"]["status"])'
  local i; for i in 1 2 3; do curl -sS -o /dev/null -w '%{http_code}\n' -d comment_post_ID=1 -d "author=Visitor $i" -d "email=v$i@example.invalid" \
      --data-urlencode "comment=Comment number $i, with <b>tags</b> & ümlauts" "$(U /wp-comments-post.php)"; done
  curl -sS -o /dev/null -w '%{http_code}\n' -d comment_post_ID=1 -d author=Dup -d email=v1@example.invalid --data-urlencode 'comment=Comment number 1, with <b>tags</b> & ümlauts' "$(U /wp-comments-post.php)"
  mysql -uroot --socket="$TMPDIR/db.sock" -N -e "SELECT comment_author, comment_approved, comment_content FROM wp.wp_comments ORDER BY comment_ID"
  get "$(U '/?rest_route=/wp/v2/comments&post=1')"; py 'import json, sys; [print(c["author_name"], c["content"]["rendered"].strip()) for c in json.load(sys.stdin)]'
  get "$(U '/?feed=comments-rss2')"; grep -oE '<title>[^<]*</title>' "$TMPDIR/page"
  get "$(U '/?rest_route=/wp/v2/search&search=hello')"; py 'import json, sys; [print(r["id"], r["title"], r["type"]) for r in json.load(sys.stdin)]'
  get "$(U '/?rest_route=/oembed/1.0/embed&url=http://127.0.0.1:'"$CV_PORT"'/?p=1')"; py 'import json, sys; d = json.load(sys.stdin); print(d["type"], d["title"], d["provider_name"])'
  down; }
