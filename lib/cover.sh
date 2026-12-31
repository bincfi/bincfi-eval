# SPDX-License-Identifier: BSD-2-Clause
# lib/cover.sh -- sourced by `bce cover`. Coverage scenarios for real-world programs, kept apart from the
# functional suites (`bce test`, which run each server's own upstream test suite). One file per program in
# cover/<app>.sh; each scenario (a function sc_<name>) runs twice in identical scratch directories (same paths):
# as the original, then protected by variant $BCV as a whole process (the program, its libraries, its dlopen
# modules and the programs it executes, all from the variant's store, deny mode). The oracle is differential:
# exit codes, stdout, stderr (minus binCFI's own lines) and the files the scenario leaves must be the same.
#
# Verdicts (the protected run's, worst first):
#   VIOLATION  binCFI reported a CFI or shadow-stack violation (any process of the scenario)
#   JIT        deny mode refused executable memory outside any module (JIT code); the note says whether the
#              program fell back with the same behaviour (pcre2 does) or behaved differently
#   MISS       a module was not in the store even after auto-prewarming it (see below)
#   TIMEOUT    the protected run hit CV_TIMEOUT, the original did not
#   CRASH      a step died of a signal under protection, not in the original
#   DIFF       exit codes, stdout, stderr or files differ (NONDET: the original also differs from itself)
#   WARN       same behaviour, but binCFI warned that something ran without CFI (exec not followed, ...)
#   PASS       same behaviour, no binCFI message
#   BROKEN     the scenario itself failed in bash on the original run (cover/<app>.sh: line N: ..., a server
#              that never listened, cv_broken): it tests nothing until fixed; the protected run is not made
#   SKIP       the scenario says it cannot run here (cv_skip)
# A module or child program missing from the store (binCFI's "denied: not instrumented: P", or "exec not
# followed ... (not in the store)") is prewarmed and the scenario re-run, while runs reveal new ones (up to 12); listed
# in runs/<v>/cover/auto-prewarm.tsv (a dlopen or exec that `bincfi prewarm` of the app did not predict).
# A scenario's own filter can drop binCFI's lines (grep -v, 2>/dev/null): when a protected run misbehaves and shows
# no miss, it is run once more with BINCFI_LOG=<file> (the loader's messages go to the file instead), and misses
# found there are prewarmed the same way (note: "misses hidden by the scenario's output filter").
# An app that sets CV_WAIT runs protected in wait mode instead of deny, after the same prewarm: bincfid, serving the
# variant's store, rewrites what no prewarm can know (varnish's vgc.so, compiled at run time). CV_WAIT holds the name
# patterns it must have rewritten in every protected run, read from its log: a run without them is BROKEN, not PASS.
# Anything else it rewrote is a gap of the prewarm: in the note and in auto-prewarm.tsv.
CV_DIR=$EV/cover
CV_APPS_LIGHT="lynx curl wget git openssl ssh sqlite3 perl python3 bash vim gawk sed grep diffutils archive file iconv binutils gdb poppler groff icu apt sgdisk make rsync"
CV_APPS_HEAVY="tshark gcc"
# Bin-CFI paper's programs (Figure 7 and section 5) not in light: GUIs on a private X display (cv_gui), mplayer,
# clang-built ssh/scp (lib/build-openssh-clang.sh); okular in place of Adobe Reader 9 (32-bit only). The paper's
# perl, vim, lynx, ssh/scp, binutils are in light; coreutils is tested by binCFI's scripts/coreutils_check.py (make check)
CV_APPS_PAPER="gedit evince okular gimp lyx mplayer wireshark sshclang"
# cloud software (tier 1 and 2 of the deployment targets, 2026-12-28) that runs under binCFI: every scenario PASSes
# protected on the latest main. An app that does not run is in no group (CV_APPS_UNGROUPED) until it does.
CV_APPS_CLOUD="valkey redis memcached nginx haproxy apache postgresql mysql mariadb wordpress node bind9 unbound squid varnish imagemagick pyapp ssh"
# in no group, so not in 'all' or bce func: run by name (bce cover <v> ffmpeg). Each has an open binCFI issue.
CV_APPS_UNGROUPED="ffmpeg"
CV_UNGROUPED_WHY="ffmpeg: #35 (dav1d false violation; x264/x265 silent diffs)"
CV_TIMEOUT=${CV_TIMEOUT:-300}
CV_T=/tmp/bce-cover-$BCV              # scratch; the scenario runs in $CV_T/w (work/ home/ tmp/)
CV_OUT=$RUNS/cover

cv_log() { echo "$*" >> "$CV_OUT/cover.log"; }

cover_list() {
  printf '%-10s %-5s %-9s %s\n' APP SCEN INSTALLED "PROGRAMS (first: the app)"
  local a; for a in $(cv_expand all) $CV_APPS_UNGROUPED; do
    ( source "$CV_DIR/$a.sh"; local n miss="" p
      n=$(declare -F | awk '{print $3}' | grep -c '^sc_')
      for p in "${CV_PROGS[@]}"; do [ -e "$p" ] || miss="$miss ${p##*/}"; done
      printf '%-10s %-5s %-9s %s\n' "$a" "$n" "${miss:+no:}${miss:-yes}" "$(printf '%s ' "${CV_PROGS[@]##*/}" | cut -c1-90)" )
  done
  echo "heavy (only with 'heavy' or 'all'): $CV_APPS_HEAVY"
  echo "paper (only with 'paper' or 'all'; Bin-CFI paper's programs not in light): $CV_APPS_PAPER"
  echo "cloud (only with 'cloud' or 'all'; cloud software that runs under binCFI): $CV_APPS_CLOUD"
  echo "not in any group (does not run under binCFI; by name only): $CV_APPS_UNGROUPED -- $CV_UNGROUPED_WHY"
}

# group names -> app names, in order, each app once (an app may be in two groups, e.g. ssh in light and cloud)
cv_expand() {
  local w g a seen=" " out=()
  for w in "$@"; do
    case $w in
      light) g=$CV_APPS_LIGHT;; heavy) g=$CV_APPS_HEAVY;; paper) g=$CV_APPS_PAPER;; cloud) g=$CV_APPS_CLOUD;;
      all) g="$CV_APPS_LIGHT $CV_APPS_HEAVY $CV_APPS_PAPER $CV_APPS_CLOUD";; *) g=$w;;
    esac
    for a in $g; do [[ $seen == *" $a "* ]] || { out+=("$a"); seen+="$a "; }; done
  done
  echo "${out[*]}"
}

# ---------- shared fixtures: a CA and server certificates, the test HTTP(S) server ----------
cv_fixtures() {
  CV_FX=$CV_T/fx; export CV_FX
  if [ ! -f "$CV_FX/ok" ]; then
    rm -rf "$CV_FX"; mkdir -p "$CV_FX"
    ( cd "$CV_FX" && set -e
      openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.crt -days 3650 -subj "/CN=bce test CA" \
              -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign 2>/dev/null
      for n in server client; do
        openssl req -newkey rsa:2048 -nodes -keyout $n.key -out $n.csr -subj "/CN=$( [ $n = server ] && echo localhost || echo bce-client)" 2>/dev/null
        printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\nbasicConstraints=CA:FALSE\n' > $n.ext
        openssl x509 -req -in $n.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 3650 -extfile $n.ext -out $n.crt 2>/dev/null
      done
      cat server.crt server.key > server.pem
      openssl ecparam -name prime256v1 -genkey -noout -out ec.key 2>/dev/null
      openssl req -new -x509 -key ec.key -out ec.crt -days 3650 -subj /CN=localhost 2>/dev/null
      mkdir -p static; touch ok ) || { echo "cover: fixture creation failed" >&2; return 1; }
  fi
}
cv_free_port() { python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
cv_httpd_start() {   # the shared server: plain HTTP and HTTPS (original python, deterministic headers)
  [ -n "$CV_HTTPD_PID" ] && return 0
  local p1 p2; p1=$(cv_free_port); p2=$(cv_free_port)
  setsid python3 -I "$CV_DIR/srv/httpd.py" "$p1" "$p2" "$CV_FX/server.crt" "$CV_FX/server.key" "$CV_FX/static" > "$CV_T/httpd.log" 2>&1 &
  CV_HTTPD_PID=$!
  for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$p1/" && break; sleep 0.1; done
  export CV_HTTP=http://127.0.0.1:$p1 CV_HTTPS=https://localhost:$p2 CV_HTTP_PORT=$p1 CV_HTTPS_PORT=$p2
}
cv_httpd_stop() { [ -n "$CV_HTTPD_PID" ] && kill -- -"$CV_HTTPD_PID" 2>/dev/null; CV_HTTPD_PID=; }

# ---------- wait mode (CV_WAIT): bincfid for the variant's store, on a socket of the harness's own ----------
CV_SOCK=$CV_T/svc/bincfid.sock
cv_daemon_start() {
  mkdir -p "$CV_T/svc"; chmod 700 "$CV_T/svc"; CV_DAEMON=1
  "$B" daemon start --store "$BINCFI_STORE" --socket "$CV_SOCK" --loader "$LDR" >> "$CV_OUT/cover.log" 2>&1
}
cv_daemon_stop() { [ -n "$CV_DAEMON" ] && "$B" daemon stop --store "$BINCFI_STORE" --socket "$CV_SOCK" >> "$CV_OUT/cover.log" 2>&1; CV_DAEMON=; }
cv_service_ends() {   # log offset -> "done NAME" or "fail NAME: reason", one per rewrite the service ended since then
  python3 -I - "$BINCFI_STORE/bincfid.log" "$1" <<'PY'
import json, sys
with open(sys.argv[1], "rb") as f:
    f.seek(int(sys.argv[2]))
    for line in f:
        e = json.loads(line)
        if e.get("event") == "end":
            print(e["result"], e["name"] + (": " + str(e.get("reason")) if e["result"] != "done" else ""))
PY
}

# ---------- one run of one scenario ----------
cv_exec() {  # side (orig|cfi|orig2) -> leaves $CV_W/{out,err,srv.err,rclog,exit,files,time}
  local side=$1 W=$CV_T/w
  rm -rf "$W"; mkdir -p "$W/home" "$W/tmp"; cp -a "$CV_IN" "$W/work"; : > "$W/rclog"; : > "$W/srv.err"
  local ldd=; [ "$side" = orig ] && [ -z "$CV_NOCENSUS" ] && { ldd=$CV_T/ldd/$CV_APP.$CV_SCN; rm -f "$ldd".*; mkdir -p "$CV_T/ldd"; }
  # triage run (CV_TRIAGE=1, after a VIOLATION or CRASH): the protected run records LD_DEBUG=files too, so that the
  # addresses in its violation lines map to module and offset (lib/triage.py); it is never a compared run
  [ "$side" = cfi ] && [ -n "$CV_TRIAGE" ] && { ldd=$CV_T/tldd/$CV_APP.$CV_SCN; rm -rf "$CV_T/tldd"; mkdir -p "$CV_T/tldd"; }
  # the loader's syslog (binCFI LDR-29: notes leave a stderr that is not a terminal for syslog): a socket of the
  # harness's own, named in BINCFI_SYSLOG, collects them in $W/syslog (older loaders ignore it and use fd 2)
  local sl= slp=; if [ "$side" = cfi ]; then sl=$CV_T/syslog.sock
    python3 -I "$EV/lib/syslogd.py" "$sl" "$W/syslog" & slp=$!
    local i; for i in $(seq 100); do [ -e "$W/syslog.ready" ] && break; sleep 0.05; done; fi
  local mode=$BINCFI_UNINSTRUMENTED off=0
  [ "$side" = cfi ] && [ -n "$CV_DAEMON" ] && { mode=wait; off=$(stat -c %s "$BINCFI_STORE/bincfid.log"); }
  local t0; t0=$(date +%s%N)
  BINCFI_UNINSTRUMENTED=$mode BINCFI_SOCKET=$CV_SOCK CV_SIDE=$side CV_W=$W CV_LDDEBUG=$ldd CV_RCLOG=$W/rclog CV_SRVERR=$W/srv.err CV_LDR=$LDR CV_STORE=$BINCFI_STORE \
    CV_ROOT=$EV CV_APP=$CV_APP CV_BLOG=${CV_BLOG:-} CV_SYSLOG=$sl \
    setsid timeout -k 5 "$CV_TIMEOUT" bash "$EV/lib/cover-rt.sh" "$CV_DIR/$CV_APP.sh" "sc_$CV_SCN" \
    > "$W/out" 2> "$W/err" < /dev/null &
  local pid=$!; wait $pid; local rc=$?
  kill -KILL -- -$pid 2>/dev/null          # whatever the scenario left running (its servers)
  [ -n "$slp" ] && { sleep 0.2; kill "$slp" 2>/dev/null; wait "$slp" 2>/dev/null; rm -f "$W/syslog.ready"; }
  echo $(( ($(date +%s%N) - t0) / 1000000 )) > "$W/time"
  echo "$rc" > "$W/exit"
  [ "$mode" = wait ] && cv_service_ends "$off" > "$W/service"
  local ign=() g; for g in "${CV_IGNORE[@]}"; do ign+=(! -path "./$g"); done     # app's volatile files (git's index: inodes)
  ( cd "$W/work" && find . -mindepth 1 "${ign[@]}" \( \( -type d -printf 'd %P\n' \) -o \( -type l -printf 'l %P -> %l\n' \) \
      -o \( -type f -printf 'f %P %m %s\n' \) \) | LC_ALL=C sort > "$W/tree"
    find . -type f "${ign[@]}" -print0 | LC_ALL=C sort -z | xargs -0r sha256sum ) > "$W/files" 2>/dev/null
  cat "$W/tree" >> "$W/files"; rm -f "$W/tree"
  sort -k1,1n -k2 "$W/rclog" -o "$W/rclog"   # background and pipeline steps share a number: order by content too
}
cv_bc_lines() {  # dir -> every binCFI line the run produced (stderr, servers' stderr, stdout, syslog, files it wrote)
  { cat "$1/err" "$1/srv.err" "$1/out" "$1/syslog" 2>/dev/null; grep -rhaI "^binCFI: " "$1/work" 2>/dev/null; } | grep -a "binCFI: " | sort | uniq -c | sort -rn
}
cv_same() {  # orig-dir other-dir -> 0 if the runs behaved the same; writes a unified diff to $3
  local a=$1 b=$2 d=$3 r=0 g; : > "$d"
  # compared: copies without binCFI's own lines (they are not the program's behaviour, and are kept in binCFI-lines;
  # a scenario that merges stderr puts them on stdout too), with the app's CV_FILTER applied; out and err stay raw
  for g in "$a" "$b"; do
    grep -av "^binCFI: " "$g/out" > "$g/out.f"; grep -av "^binCFI: " "$g/err" > "$g/err.f"
    if [ -n "$CV_FILTER" ]; then sed -i -E "$CV_FILTER" "$g/out.f" "$g/err.f"; fi; done
  # step exit codes: a SIGPIPE death matches any ordinary exit (lib/rclog-same.awk)
  awk -f "$EV/lib/rclog-same.awk" "$a/rclog" "$b/rclog" \
    || { r=1; diff -u --label orig/rclog --label prot/rclog "$a/rclog" "$b/rclog" | head -200 >> "$d"; }
  local f l; for f in exit out.f files err.f; do l=${f%.f}; [ "$l" = err ] && l=stderr; [ "$l" = out ] && l=stdout
    cmp -s "$a/$f" "$b/$f" || { r=1; diff -u --label "orig/$l" --label "prot/$l" "$a/$f" "$b/$f" | head -200 >> "$d"; }
  done
  return $r
}

cv_scenario() {  # app scenario -> prints one verdict line, appends to results
  CV_SCN=$2; local D=$CV_T/res/$1/$2 R=$CV_OUT/$1/$2 st= note= tries=0 done_pw=
  rm -rf "$D" "$R"; mkdir -p "$D" "$R"
  export CV_PORT CV_PORT2; CV_PORT=$(cv_free_port); CV_PORT2=$(cv_free_port)   # the same in every run of the scenario
  cv_exec orig
  # the LD_DEBUG census must not change what the original does: a sandboxed child (man-db's seccomp, sshd's
  # preauth) cannot open LD_DEBUG_OUTPUT and prints the census on its stdout or stderr: run again without it
  if [ -z "$CV_NOCENSUS" ] && cat "$CV_T/w"/{out,err,srv.err} 2>/dev/null | grep -aqE '^ +[0-9]+:'$'\t''+(file=|calling init|find library|search path|trying file)'; then
    note="LD_DEBUG census off (a child printed it)"; rm -f "$CV_T/ldd/$CV_APP.$CV_SCN".*; CV_NOCENSUS=1 cv_exec orig; fi
  mv "$CV_T/w" "$D/orig"
  if [ -f "$D/orig/skip" ]; then st=SKIP; note=$(cat "$D/orig/skip"); fi
  # a scenario that fails in bash itself (a typo, a missing helper, a server that never listened) tests nothing,
  # however the protected run compares: BROKEN, judged on the original run alone
  local brk; brk=$(cat "$D/orig"/{out,err,srv.err} 2>/dev/null | grep -a -m1 -E "(cover/[a-z0-9_]+|cover-rt)\.sh: line [0-9]+: |^cv_(wait_port|wait_file|win|nowin|gui|exit|broken): ")
  [ -z "$st" ] && [ -n "$brk" ] && { st=BROKEN; note="scenario bug: ${brk#$EV/}"; }
  while [ -z "$st" ]; do
    # validating (orig against orig): start the second run in a later second, so that anything stamped with the
    # time of day (to the second) differs and shows as NONDET here, not as a DIFF on some later variant run
    [ "$BCV" = orig ] && sleep 1.1
    cv_exec "$( [ "$BCV" = orig ] && echo orig2 || echo cfi )"; rm -rf "$D/prot"; mv "$CV_T/w" "$D/prot"
    local bc; bc=$(cv_bc_lines "$D/prot")
    if echo "$bc" | grep -q "loader is stale"; then echo "cover: the loader of $BCV is stale: ./bce refresh $BCV" >&2; exit 3; fi
    local miss; miss=$(echo "$bc" | grep -aoE "denied: not instrumented: [^ ]+|exec not followed, CFI not enforced: [^ ]+ \((static, )?not in the store" \
                       | sed -E 's/.*: ([^ ]+).*/\1/' | sort -u)
    local np; for np in "${CV_NOPREWARM[@]}"; do miss=$(echo "$miss" | while read -r m; do [[ $m == $np ]] || echo "$m"; done); done
    # a scenario's own filter (grep -v, 2>/dev/null) can drop binCFI's lines, and then a refused module looks like
    # a plain failure: when the run misbehaves and shows no miss, run it once more with the loader's messages sent
    # to a file (BINCFI_LOG; a variant without it writes none, and nothing changes)
    if [ "$BCV" != orig ] && [ -z "$miss" ] && [ $tries -lt 12 ] && ! cv_same "$D/orig" "$D/prot" /dev/null; then
      local L=$CV_T/blog; rm -f "$L"; CV_BLOG=$L cv_exec cfi; rm -rf "$D/diag"; mv "$CV_T/w" "$D/diag"
      if [ -s "$L" ]; then cat "$L" >> "$R/binCFI-log"
        local hid; hid=$(grep -aoE "denied: not instrumented: [^ ]+|exec not followed, CFI not enforced: [^ ]+ \((static, )?not in the store" "$L" \
                         | sed -E 's/.*: ([^ ]+).*/\1/' | sort -u)
        for np in "${CV_NOPREWARM[@]}"; do hid=$(echo "$hid" | while read -r m; do [[ $m == $np ]] || echo "$m"; done); done
        hid=$(echo $hid); if [ -n "$hid" ]; then miss=$hid
          [[ $note == *"hidden by the scenario"* ]] || note="${note:+$note; }misses hidden by the scenario's output filter (found with BINCFI_LOG)"; fi
      fi
    fi
    # retry while each run reveals modules not prewarmed yet (a library that loads plugins one by one and stops at
    # the first refusal, libsasl2's, shows one more per run); a miss that prewarming did not cure ends it
    local new; new=$(for m in $miss; do [[ " $done_pw " == *" $m "* ]] || echo "$m"; done)
    if [ -n "$new" ] && [ $tries -lt 12 ]; then
      tries=$((tries + 1)); done_pw="$done_pw $new"
      local m; for m in $new; do printf '%s\t%s/%s\t%s\n' "$(date -Is)" "$1" "$2" "$m" >> "$CV_OUT/auto-prewarm.tsv"; done
      # a relative path (make's `load ./bce.so`) is the scenario's file: prewarm its copy (the store is keyed by build-id)
      local abs=(); for m in $new; do if [[ $m == /* ]]; then abs+=("$m"); elif [ -f "$D/prot/work/$m" ]; then abs+=("$D/prot/work/$m")
        else abs+=("$(find "$D/prot/work" -name "${m##*/}" -type f | head -1)"); fi; done   # (a subdirectory's)
      cv_log "prewarm (miss in $1/$2): ${abs[*]}"; "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS -q "${abs[@]}" >> "$CV_OUT/cover.log" 2>&1
      continue
    fi
    [ -n "$done_pw" ] && note="${note:+$note; }auto-prewarmed ($tries runs):$(for m in $done_pw; do printf ' %s' "${m##*/}"; done)"
    if echo "$bc" | grep -qE "CFI violation|binCFI: shadow stack:"; then st=VIOLATION; note="${note:+$note; }$(echo "$bc" | grep -m1 -E "CFI violation|shadow stack:" | sed 's/^ *[0-9]* //')"
      # the violating process may be a helper (gdb's ret-to-NX self-test child): does the rest behave the same?
      if cv_same "$D/orig" "$D/prot" "$R/diff"; then note="$note; otherwise same behaviour"; else note="$note; behaviour differs (diff)"; fi
    elif echo "$bc" | grep -q "denied: executable memory"; then st=JIT   # refused JIT code: did the program fall back?
      if cv_same "$D/orig" "$D/prot" "$R/diff"; then note="${note:+$note; }refused, fell back: same behaviour"
      else note="${note:+$note; }refused: behaviour differs (diff)"; fi
    elif [ -n "$miss" ]; then st=MISS; note="${note:+$note; }still missing: $(echo $miss | tr ' ' ',')"
    elif [ "$(cat "$D/prot/exit")" -ge 124 ] && [ "$(cat "$D/prot/exit")" != "$(cat "$D/orig/exit")" ] \
         && [ "$(cat "$D/prot/exit")" -le 137 ] && [ "$(cat "$D/prot/exit")" != 126 ]; then st=TIMEOUT
    elif ! cv_same "$D/orig" "$D/prot" "$R/diff"; then
      if join -j1 <(awk '{print $1"/"$2, $3}' "$D/orig/rclog") <(awk '{print $1"/"$2, $3}' "$D/prot/rclog") \
           | awk '$3 >= 128 && $3 != 141 && $3 != $2 {f=1} END {exit !f}'; then st=CRASH
         note="${note:+$note; }$(join -j1 <(awk '{print $1"/"$2, $3}' "$D/orig/rclog") <(awk '{print $1"/"$2, $3}' "$D/prot/rclog") | awk '$3 >= 128 && $3 != 141 && $3 != $2 {print "step " $1 " rc " $2 " -> " $3; exit}')"
      else st=DIFF; fi
      if [ $st = DIFF ]; then   # does the original differ from itself? then the scenario needs a filter
        cv_exec orig2; rm -rf "$D/orig2"; mv "$CV_T/w" "$D/orig2"
        cv_same "$D/orig" "$D/orig2" "$R/diff.orig2" || st=NONDET
      fi
    elif [ -n "$bc" ]; then st=WARN; note="${note:+$note; }$(echo "$bc" | sed 's/^ *[0-9]* //' | grep -m1 WARNING)"
    else st=PASS; fi
  done
  # wait mode: was it what made the run work? (the service's log, not the environment we set)
  if [ -f "$D/prot/service" ]; then
    local pat kind name hit extra=
    for pat in "${CV_WAIT[@]}"; do hit=
      while read -r kind name; do [[ $kind = done && $name == $pat ]] && hit=1; done < "$D/prot/service"
      [ -z "$hit" ] && [[ $st = PASS || $st = WARN ]] && { st=BROKEN; note="${note:+$note; }wait mode not exercised: bincfid rewrote no $pat"; }; done
    while read -r kind name; do hit=; for pat in "${CV_WAIT[@]}"; do [[ $name == $pat ]] && hit=1; done
      [ -z "$hit" ] && { extra+=" ${name##*/}"; printf '%s\t%s/%s\t%s\n' "$(date -Is)" "$1" "$2" "$name" >> "$CV_OUT/auto-prewarm.tsv"; }; done < "$D/prot/service"
    [ -n "$extra" ] && note="${note:+$note; }not prewarmed, left to bincfid:$extra"
  fi
  # triage data for a violation or a crash: one more protected run with LD_DEBUG=files (module bases) and the kernel
  # log lines it caused (segfault ... in <module>[base+size]); lib/triage.py reads them (bce triage, bce func)
  case $st in VIOLATION|CRASH) [ "$BCV" != orig ] && [ -z "$CV_NOTRIAGE" ] && cv_triage_run "$D" "$R";; esac
  local s; for s in orig prot; do [ -d "$D/$s" ] || continue; mkdir -p "$R/$s"
    cp "$D/$s"/{out,err,srv.err,syslog,syslog.procs,service,rclog,exit,files,time} "$R/$s/" 2>/dev/null; done
  [ -d "$D/prot" ] && cv_bc_lines "$D/prot" > "$R/binCFI-lines"
  [ -s "$R/diff" ] || rm -f "$R/diff"
  case $st in PASS|SKIP) rm -rf "$D";; esac      # keep the work trees of the others for inspection
  local known; known=$(awk -F'\t' -v k="$1/$2" '$1==k{print $2}' "$EV/expected/cover.known" 2>/dev/null)
  local t1 t2; t1=$(cat "$R/orig/time" 2>/dev/null); t2=$(cat "$R/prot/time" 2>/dev/null)
  printf '%s\t%s/%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -Is)" "$1" "$2" "$st" "${t1:-0}" "${t2:-0}" "${known:+KNOWN: $known}" "$note" >> "$CV_OUT/results.tsv"
  CV_COUNT[$st]=$(( ${CV_COUNT[$st]:-0} + 1 ))
  case $st in PASS|SKIP) ;; *) printf '  %-9s %-34s %s%s\n' "$st" "$1/$2" "${known:+[known] }" "$(echo "$note" | cut -c1-150)";; esac
}

cv_triage_run() {  # D R -> R/triage/{ldd.PID..., binCFI-lines, dmesg, exit, rclog, err}
  local D=$1 R=$2 t0; t0=$(dmesg 2> /dev/null | tail -1 | sed -nE 's/^\[ *([0-9.]+)\].*/\1/p')   # the ring is full: by time
  CV_TRIAGE=1 cv_exec cfi; rm -rf "$R/triage"; mkdir -p "$R/triage"
  cp "$CV_T/tldd"/* "$R/triage/" 2> /dev/null
  cv_bc_lines "$CV_T/w" > "$R/triage/binCFI-lines"
  cp "$CV_T/w"/{exit,rclog} "$R/triage/" 2> /dev/null; tail -c 20000 "$CV_T/w/err" > "$R/triage/err" 2> /dev/null
  dmesg 2> /dev/null | awk -v t="${t0:-0}" '{x = $0; sub(/^\[ */, "", x); if (x + 0 > t + 0) print}' | grep -aE "segfault|general protection|trap|invalid opcode" | tail -20 > "$R/triage/dmesg"
  rm -rf "$CV_T/w" "$CV_T/tldd"
}

cv_modules() {  # app -> runs/<v>/cover/modules/<app>.txt: the objects the original scenarios loaded (LD_DEBUG)
  mkdir -p "$CV_OUT/modules"
  cat "$CV_T"/ldd/"$1".* 2>/dev/null | sed -nE 's/.*calling init: (.*)/\1/p; s/.*file=([^ ]+) \[0\];  dynamically loaded by.*/dlopen \1/p' \
    | sort | uniq -c | sort -rn > "$CV_OUT/modules/$1.txt"
}

cover_app() {  # app [scenario-glob]
  local app=$1 pat=${2:-*} f=$CV_DIR/$1.sh
  [ -f "$f" ] || { echo "cover: no such app $app (have: $(cv_expand all) $CV_APPS_UNGROUPED)"; return; }
  local t0=$SECONDS
  # what the app file declares, read in a subshell so apps cannot leak functions into each other
  local decl; decl=$(source "$f"; declare -p CV_PROGS CV_PREWARM CV_MANIFESTS CV_NEEDS CV_IGNORE CV_NOPREWARM CV_PREWARM_EXCLUDE CV_JIT CV_WAIT CV_TIMEOUT CV_FILTER CV_NOCENSUS 2>/dev/null;
                     echo "CV_SCENS='$(declare -F | awk '{print $3}' | sed -n 's/^sc_//p' | tr '\n' ' ')'")
  local CV_PROGS=() CV_PREWARM=() CV_MANIFESTS=() CV_NEEDS=() CV_IGNORE=() CV_NOPREWARM=() CV_PREWARM_EXCLUDE=() CV_JIT=() CV_WAIT=() CV_SCENS CV_TIMEOUT=$CV_TIMEOUT CV_FILTER= CV_NOCENSUS=; eval "$decl"
  local p miss=; for p in "${CV_PROGS[@]}"; do [ -e "$p" ] || miss="$miss $p"; done
  if [ -n "$miss" ]; then printf '%-10s SKIP not installed:%s\n' "$app" "$miss"; return; fi
  if [ "$BCV" != orig ] && [ ${#CV_WAIT[@]} -gt 0 ] && ! "$B" daemon --help > /dev/null 2>&1; then
    printf '%-10s SKIP needs wait mode (binCFI 0.4.0): this variant has no bincfid\n' "$app"; return; fi
  [[ " ${CV_NEEDS[*]} " == *" http "* ]] && cv_httpd_start
  if [ "$BCV" != orig ]; then
    # a built-in manifest by name; paths and globs go into a manifest file of their own (one pattern per line)
    local mf=() m mfile=$CV_T/manifest.$app; : > "$mfile"
    # a glob that matches nothing here (a plugin directory this machine's packages lack) would stop the whole
    # prewarm (`bincfi: ...: matches nothing`): left out, with a note in cover.log
    for m in "${CV_MANIFESTS[@]}"; do if [[ $m == */* ]]; then
        if compgen -G "$m" > /dev/null; then echo "$m" >> "$mfile"; else cv_log "($app: manifest pattern matches nothing here, left out: $m)"; fi
      else mf+=(--manifest "$m"); fi; done
    [ -s "$mfile" ] && mf+=(--manifest "$mfile")
    # modules the app's prewarm must leave out (CV_PREWARM_EXCLUDE: one the rewriter cannot do here, libLLVM 20 on
    # 16 GB); `bincfi prewarm --exclude` exists since PR #14 (older variants predict less and need no exclusion)
    if [ ${#CV_PREWARM_EXCLUDE[@]} -gt 0 ] && "$B" prewarm --help 2>/dev/null | grep -q -- --exclude; then
      for m in "${CV_PREWARM_EXCLUDE[@]}"; do mf+=(--exclude "$m"); done; fi
    cv_log "== prewarm $app: ${CV_PROGS[*]} ${CV_PREWARM[*]} ${mf[*]}"
    local pt0=$SECONDS
    "$B" prewarm --loader "$LDR" --store "$BINCFI_STORE" $REWRITE_FLAGS -q "${mf[@]}" "${CV_PROGS[@]}" "${CV_PREWARM[@]}" >> "$CV_OUT/cover.log" 2>&1 \
      || echo "  (prewarm of $app reported errors: see runs/$BCV/cover/cover.log)"
    [ $((SECONDS - pt0)) -gt 20 ] && echo "  ($app: prewarm $(fmt_t $((SECONDS - pt0))))"
    # JIT engines the app is opted in to, as deployed (`bincfi jit enable PROG ENGINE...`, binCFI v0.3.0 and later):
    # CV_JIT entries are PROG:ENGINE[ ENGINE]; a variant without the jit command runs them refused (verdict JIT)
    if [ ${#CV_JIT[@]} -gt 0 ]; then
      if "$B" jit --help > /dev/null 2>&1; then
        for m in "${CV_JIT[@]}"; do cv_log "== jit enable ${m%%:*} ${m#*:}"
          # options after the program: Python < 3.12.7 and 3.13.0 (Ubuntu 24.04 has 3.12.3) refuse
          # `jit enable --store S PROG` ("unrecognized arguments"), as its program and engines are both optional
          "$B" jit enable "${m%%:*}" ${m#*:} --store "$BINCFI_STORE" >> "$CV_OUT/cover.log" 2>&1 \
            || echo "  ($app: jit enable ${m%%:*} failed: see runs/$BCV/cover/cover.log)"; done
      else cv_log "($app: this variant has no 'bincfi jit': ${CV_JIT[*]} not opted in)"; fi
    fi
  fi
  [ -n "$CV_PREWARM_ONLY" ] && { echo "$app: prewarmed ($(fmt_t $((SECONDS - t0))))"; return; }   # CV_PREWARM_ONLY=1 bce cover <v> ...
  # inputs, made once per app by the original tools (cv_setup runs with the same runtime as the scenarios)
  CV_APP=$app; CV_IN=$CV_T/in/$app; rm -rf "$CV_IN"; mkdir -p "$CV_IN"
  CV_SIDE=setup CV_W=$CV_T/in CV_SETUP_DIR=$CV_IN CV_ROOT=$EV CV_APP=$app CV_RCLOG=/dev/null CV_SRVERR=/dev/null \
    bash "$EV/lib/cover-rt.sh" "$f" cv_setup > "$CV_T/in/$app.setup.log" 2>&1 \
    || { echo "$app: cv_setup failed (log: $CV_T/in/$app.setup.log)"; tail -5 "$CV_T/in/$app.setup.log"; return; }
  if [ "$BCV" != orig ] && [ ${#CV_WAIT[@]} -gt 0 ]; then   # after the prewarm: only what it cannot know is left
    cv_daemon_start || { echo "$app: bincfid did not start (runs/$BCV/cover/cover.log)"; CV_DAEMON=; return; }; fi
  declare -A CV_COUNT=()
  local s n=0; for s in $CV_SCENS; do
    [[ $s == $pat ]] || continue; n=$((n + 1)); cv_scenario "$app" "$s"; done
  cv_daemon_stop
  cv_modules "$app"
  local summ="" k; for k in PASS WARN DIFF NONDET CRASH TIMEOUT MISS JIT VIOLATION BROKEN SKIP; do
    [ -n "${CV_COUNT[$k]}" ] && summ="$summ $k=${CV_COUNT[$k]}"; done
  local line; line=$(printf '%-10s %3d scenarios:%s | modules %d (dlopen %d) | %s' "$app" "$n" "$summ" \
    "$(grep -vc ' dlopen ' "$CV_OUT/modules/$app.txt")" "$(grep -c ' dlopen ' "$CV_OUT/modules/$app.txt")" "$(fmt_t $((SECONDS - t0)))")
  # a run of some scenarios only is marked partial: the report takes its census and time from the last full run
  echo "$line"; printf '%s\t%s\t%s\t%s\n' "$(date -Is)" "${COMMIT:-orig}" "$line" "$([ "$pat" = '*' ] || echo partial)" >> "$CV_OUT/summary.tsv"
}

cover_main() {
  mkdir -p "$CV_OUT" "$CV_T"; local list="$*" pat=
  [ -z "$list" ] && list=light
  list=$(cv_expand $list)
  unset LD_LIBRARY_PATH          # variant.sh points it at the bce root; the scenarios use the system's programs
  cv_fixtures || return 1
  trap 'cv_httpd_stop; cv_daemon_stop' EXIT
  echo "# bce cover $BCV (${COMMIT:-orig}) $(date -Is): $list" >> "$CV_OUT/cover.log"
  local a; for a in $list; do
    if [[ $a == */* ]]; then cover_app "${a%%/*}" "${a#*/}"; else cover_app "$a"; fi
  done
  cv_httpd_stop
  # latest verdict of every scenario ever run on this variant
  [ -f "$CV_OUT/results.tsv" ] && awk -F'\t' '{last[$2]=$0} END{for(k in last) print last[k]}' "$CV_OUT/results.tsv" | sort -t$'\t' -k2,2 > "$CV_OUT/latest.tsv"
  echo "details: runs/$BCV/cover/<app>/<scenario>/{diff,binCFI-lines,orig/,prot/}; verdicts: runs/$BCV/cover/latest.tsv;"
  echo "         work trees of non-PASS scenarios: $CV_T/res/<app>/<scenario>/{orig,prot}/work"
}
