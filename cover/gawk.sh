# SPDX-License-Identifier: BSD-2-Clause
# cover/gawk.sh -- GNU awk 5.2 (readline, MPFR/GMP, dynamic extensions). Not in binCFI's suite. Regex and
# arrays of arrays, asort/asorti with user comparison functions (callbacks), PROCINFO["sorted_in"], gensub/
# patsplit/FPAT, strftime/mktime, -M arbitrary precision (MPFR), @load extensions (filefuncs, fork, readdir,
# readfile, inplace, ordchr, rwarray, time, revoutput, intdiv), coprocesses and command pipes (followed
# children), namespaces, indirect calls, --profile/--dump-variables/--lint, BEGINFILE/ENDFILE, RS regex.
CV_PROGS=(/usr/bin/gawk)
CV_PREWARM=(/usr/bin/sort /usr/bin/dash /usr/bin/bash /usr/bin/tr /usr/bin/cat /usr/bin/date)
CV_MANIFESTS=("/usr/lib/x86_64-linux-gnu/gawk/*.so")

cv_setup() {
  seq 1 5000 | awk '{printf "%d,user%d,%s,%d.%02d\n", $1, $1 % 97, ($1 % 3 ? "x" : "\"quoted, field\""), $1 % 1000, $1 % 100}' > data.csv
  printf 'alpha beta\ngamma delta epsilon\n\nzeta\n---\neta theta\n' > words.txt; printf 'k3 c\nk1 a\nk2 b\n' > kv.txt
}
A() { x gawk "$@"; local rc=$?; [ $rc = 0 ] || echo "[gawk rc=$rc]"; }

sc_arrays_sorting() { A -F, '
function cmp_num_desc(i1, v1, i2, v2) { return v2 - v1 }
function cmp_len(i1, v1, i2, v2) { return length(i1) != length(i2) ? length(i1) - length(i2) : (i1 < i2 ? -1 : i1 > i2) }
{ cnt[$2]++; sum[$2] += $4; byuser[$2][$1] = $4 }
END {
  n = asort(sum, sorted); printf "%d users, min %.2f max %.2f\n", n, sorted[1], sorted[n]
  n = asorti(cnt, keys, "cmp_len"); printf "first keys: %s %s %s last %s\n", keys[1], keys[2], keys[3], keys[n]
  PROCINFO["sorted_in"] = "cmp_num_desc"; i = 0; for (u in sum) { if (++i > 3) break; printf "top %s %.2f\n", u, sum[u] }
  PROCINFO["sorted_in"] = "@ind_str_asc"; i = 0; for (u in byuser) { if (++i > 2) break; printf "%s:", u; PROCINFO["sorted_in"] = "@val_num_desc"; j = 0; for (k in byuser[u]) { if (++j > 3) break; printf " %s=%s", k, byuser[u][k] } print ""; PROCINFO["sorted_in"] = "@ind_str_asc" }
  print isarray(byuser), isarray(byuser["user1"]), typeof(byuser), typeof(cnt["user1"]), typeof(nosuch), length(byuser["user5"])
  delete byuser["user5"]; print length(byuser); split("c b a", arr); n = asort(arr, out, "@val_str_desc"); print out[1] out[2] out[3]
}' data.csv; }
sc_regex_strings() { A -F, '
BEGIN { IGNORECASE = 0 }
$3 ~ /^"/ { q++ } /user(1|2)[0-9]\>/ { u++ } match($0, /([0-9]+),user([0-9]+)/, m) && m[2] == 42 { hits = hits " " m[1] }
END {
  print q, u, substr(hits, 1, 40)
  s = "The Quick Brown Fox Jumps"; print gensub(/([A-Z])([a-z]+)/, "\\2\\1", "g", s); print gensub(/o/, "0", 2, s); t = s; n = gsub(/[aeiou]/, "<&>", t); print n, t
  n = patsplit("a1b22c333d", parts, /[0-9]+/, seps); print n, parts[1], parts[3], seps[0], seps[3]
  print toupper(s), tolower(s), length(s), index(s, "Brown"), sprintf("%-8s|%5.2f|%x|%o|%e|%c|%i|%*d", "ab", 3.14159, 255, 8, 1234.5, 66, 42.9, 6, 7)
  IGNORECASE = 1; print ("QUICK" ~ /quick/) ? "icase" : "case"; IGNORECASE = 0; print ("QUICK" ~ /quick/) ? "icase" : "case"
  print strtonum("0x1F"), strtonum("017"), and(0xff, 0x0f), or(1, 6), xor(5, 3), lshift(1, 20), rshift(1024, 3), compl(0) > 0
  print match("aaa bbb", /b+/), RSTART, RLENGTH; print split("a:b::c", f, /:+/, s2), f[3], length(s2[1])
  print "été 日本" ~ /^\w+ \w+$/, length("été"), substr("日本語", 2, 1), index("日本語", "語")
}' data.csv; }
sc_fpat_rs_files() { A 'BEGIN { FPAT = "([^,]*)|(\"[^\"]+\")" } NR % 1500 == 3 { print NF, $3, $4 }' data.csv
  A 'BEGIN { RS = "\n\n+|---\n" } { print NR ": [" $0 "] RT=" (RT == "\n\n" ? "blank" : RT == "---\n" ? "dashes" : "other") }' words.txt
  A 'BEGIN { RS = "" ; FS = "\n" } { print NR, NF, $1 }' words.txt; A 'BEGIN { FIELDWIDTHS = "2 3 *" } NR <= 3 { print $1 "|" $2 "|" $3 }' data.csv
  A 'BEGINFILE { print "begin", FILENAME } ENDFILE { print "end", FILENAME, FNR } FNR == 2 { nextfile }' words.txt kv.txt data.csv
  A 'BEGIN { while ((getline line < "kv.txt") > 0) n++; close("kv.txt"); print n; printf "out1\n" > "o1.txt"; print "out2" >> "o1.txt"; close("o1.txt"); while ((getline l < "o1.txt") > 0) print "read:", l }'
  A -v OFS=- '{ $1 = $1; print; $5 = "new"; print NF }' words.txt; A 'END { print NR, $0 }' data.csv; }
sc_time_mpfr() { A 'BEGIN { print strftime("%Y-%m-%d %H:%M:%S %j %a %b %Z", 1767225600, 1); t = mktime("2026 12 25 10 20 30"); print t, strftime("%c", t, 1)
  print strftime("%s", mktime("2024 02 29 00 00 00", 1), 1); srand(7); printf "%d %d %d\n", rand() * 1000, rand() * 1000, rand() * 1000 }'
  A -M -v PREC=200 'BEGIN { printf "%.60f\n", atan2(0, -1); x = 2 ** 300; print x; print x % 1000003; f = 1; for (i = 1; i <= 50; i++) f *= i; print f; print sqrt(2); print exp(1); print int(-7 / 2) }'
  A -M 'BEGIN { print 123456789012345678901234567890 * 987654321098765432109876543210, 2 ** 127 - 1, (2 ** 127 - 1) % 97 }'; A 'BEGIN { print 2 ** 53 + 1, 1e308 * 10, -1e308 * 10, log(-1), int("3abc"), 0.1 + 0.2 }'; }
sc_extensions() { A '@load "filefuncs"; @load "ordchr"; @load "readdir"; @load "readfile"; @load "time"; @load "intdiv"; @load "rwarray"
BEGIN { stat("kv.txt", st); print st["type"], st["size"], st["mode"] > 0; print ord("A"), chr(0x42); n = 0; while ((getline line < ".") > 0) { split(line, p, "/"); if (p[2] ~ /txt|csv/) files[p[2]] = p[3] }; PROCINFO["sorted_in"] = "@ind_str_asc"; for (f in files) printf "%s:%s ", f, files[f]; print ""
  c = readfile("kv.txt"); print length(c), gensub(/\n/, "|", "g", c); intdiv(17, 5, r); print r["quotient"], r["remainder"]; sleep(0.05); print "slept"
  a["x"] = 1; a["y"]["z"] = "nested"; writea("arr.bin", a); delete a; reada("arr.bin", a); print a["x"], a["y"]["z"]
  fts_paths[1] = "."; fts(fts_paths, FTS_PHYSICAL, res); print isarray(res["."]) }'
  cp kv.txt ip.txt; A -i inplace '{ print toupper($0) }' ip.txt; cat ip.txt; A -l fork 'BEGIN { pid = fork(); if (pid == 0) { print "in child"; exit 0 } else { waitpid(pid); print "parent waited" } }' | sort
  A -l revoutput 'BEGIN { REVOUT = 1; print "reversed output" > "/dev/stdout" }'; A -l testext 'BEGIN { print "testext loaded" }' 2>&1 | head -2; }
sc_pipes_coproc() { A 'BEGIN { cmd = "sort -r"; print "b" |& cmd; print "a" |& cmd; print "c" |& cmd; close(cmd, "to"); while ((cmd |& getline l) > 0) print "co:", l; close(cmd)
  "echo from command; exit 3" | getline r; print r, close("echo from command; exit 3"); print "x y z" | "tr a-z A-Z"; close("tr a-z A-Z")
  rc = system("echo system call; exit 5"); print "system rc", rc; while (("seq 1 3" | getline n) > 0) s += n; print "sum", s
  print "to stderr" > "/dev/stderr"; printf "%s\n", "inet" > "/dev/stdout"; PROCINFO["sort -n", "pty"] = 0 }' 2>&1; }
sc_namespaces_indirect() { A '
@namespace "geo"
function area(r) { return 3.14159 * r * r }
function awk::globalfn(x) { return "global " x }
@namespace "awk"
function add(a, b) { return a + b } function mul(a, b) { return a * b }
function fact(n) { return n <= 1 ? 1 : n * fact(n - 1) }
function apply(f, a, b) { return @f(a, b) }
BEGIN { print geo::area(2), globalfn("call"), apply("add", 3, 4), apply("mul", 3, 4), fact(20); f = "fact"; print @f(10)
  switch ("b2") { case /^a/: print "a"; break; case "b2": print "exact b2"; break; default: print "default" }
  print typeof(1), typeof("s"), typeof(@/re/), typeof(a[1]), typeof(strnum_var); x = @/ab+c/; print ("abbbc" ~ x) }'; }
sc_profile_lint_debug() { A --profile=prof.out 'function f(x) { return x * 2 } { s += f($1) } END { print s }' data.csv; grep -v -E '^\s*#' prof.out | sed 's/^ *[0-9]* *//' | head -20; rm -f prof.out
  A --dump-variables=vars.out 'BEGIN { a = 1; b["x"] = "y"; c = "str" }'; grep -E '^(a|b|c):' vars.out; rm -f vars.out
  A --lint 'BEGIN { x = y + 1; print substr("abc", 0, 5); print length() }' < /dev/null 2>&1 | sed 's/^gawk: //'; A --posix 'BEGIN { print length("abc") }'; A --traditional '{ print NF }' words.txt
  printf 'break 2\nrun\nprint $0\nprint NR\nnext\nprint NR\ncontinue\nquit\n' > dbg.cmds; printf 'BEGIN { x = 1 }\n{ y += NF }\nEND { print y }\n' > dbg.awk
  A -D -f dbg.awk words.txt < dbg.cmds > dbg.out 2>&1; grep -v -E '^\s*$' dbg.out | head -20; rm -f dbg.cmds dbg.awk dbg.out   # the debugger's run re-executes gawk
  A --version | head -1 | cut -d, -f1; A -o- 'BEGIN{x=1;if(x){print "pretty"}}' | head -5; A 'BEGIN { printf "%d\n" }' 2>&1; A 'syntax error here {' 2>&1 | head -2; }
