# SPDX-License-Identifier: BSD-2-Clause
# cover/bash.sh -- bash 5.2 (and dash). binCFI's tests/apps runs builtins only. These run external programs
# (followed children), pipelines, process substitution, coprocesses, job control, traps and signals, read with
# timeouts and fds, extglob/globstar, namerefs, parameter transformations, deep recursion, completion
# builtins, xtrace, POSIX mode, RANDOM sequences, and an interactive shell on a pty (readline, history,
# completion, job control).
CV_PROGS=(/usr/bin/bash /usr/bin/dash)
CV_PREWARM=(/usr/bin/sort /usr/bin/uniq /usr/bin/tr /usr/bin/cat /usr/bin/wc /usr/bin/head /usr/bin/sed /usr/bin/grep /usr/bin/sleep
            /usr/bin/seq /usr/bin/printf /usr/bin/env /usr/bin/ls /usr/bin/awk /usr/bin/gawk /usr/bin/mawk /usr/bin/tee /usr/bin/cut /usr/bin/true /usr/bin/false)

cv_setup() {
  mkdir -p g/a/b g/c g/.h; touch g/x.txt g/y.TXT g/a/z.txt g/a/b/deep.txt g/c/w.log g/.h/hidden.txt g/file1 g/file22 g/file333
  seq 1 3000 > nums.txt; printf 'k1 v1\nk2 v2\nk3 v3\n' > kv.txt
}
B() { x bash "$@"; echo "[rc=$?]"; }

sc_pipelines_children() { B -c '
set -o pipefail; printf "%s\n" c a b a c a | sort | uniq -c | sort -rn; echo "pipestatus ${PIPESTATUS[*]}"
false | true; echo "pipefail rc=$?"; seq 1 10000 | awk "{s+=\$1} END {print s}"; cut -d" " -f2 kv.txt | tr a-z A-Z | paste -sd,
diff <(seq 1 5) <(seq 1 6) ; echo "diff rc=$?"; wc -l < <(grep -c 7 nums.txt); tee >(wc -c > tee.count) < kv.txt > /dev/null; sleep 0.1; cat tee.count
exec 3> fd3.txt; echo to fd3 >&3; exec 3>&-; cat fd3.txt; { echo a; echo b >&2; } 2>&1 | cat -n; ( cd g && ls -a ) | wc -l; env -i FOO=bar bash -c "echo \$FOO \$PATH"
x=$(seq 1 3 | while read -r n; do echo $((n * n)); done | paste -sd+); echo "$x = $(( x ))"; command -v sort >/dev/null && echo has-sort; type -t cd ls; hash -r; echo $((2#1010 + 16#ff + 8#17))
'; }
sc_coproc_jobs_traps() { B -c '
coproc UPPER { tr a-z A-Z; }; echo "hello coproc" >&"${UPPER[1]}"; exec {UPPER[1]}>&-; read -r line <&"${UPPER[0]}"; echo "$line"; wait $UPPER_PID; echo "coproc rc=$?"
set -m; sleep 0.3 & p1=$!; (sleep 0.1; exit 4) & p2=$!; wait -n; echo "first done rc=$?"; wait $p1; echo "p1 rc=$?"; jobs; set +m
trap "echo EXIT trap" EXIT; trap "echo ERR trap at \$LINENO" ERR; trap "echo got USR1" USR1; trap "echo got USR2; trap - USR2" USR2
kill -USR1 $$; kill -USR2 $$; false; f() { trap "echo RETURN from f" RETURN; return 3; }; f; echo "f rc=$?"
( trap "echo subshell TERM; exit 9" TERM; kill -TERM $BASHPID; sleep 1 ); echo "sub rc=$?"; set -T; trap "dbg=\$((dbg+1))" DEBUG; a=1; b=2; trap - DEBUG; echo "debug traps: $dbg"
timeout 0.2 sleep 5; echo "timeout rc=$?"; ( ulimit -t 1; ulimit -t ); umask 027; touch um.txt; stat -c %a um.txt
'; }
sc_read_redirs() { B -c '
read -r -a arr <<< "one two three"; echo "${#arr[@]} ${arr[2]}"; IFS=: read -r u x uid rest <<< "user:x:1000:1000:Name:/home:/bin/sh"; echo "$u $uid"
read -t 0.2 -r nothing < <(sleep 1); echo "read timeout rc=$?"; read -n 3 -r three <<< "abcdef"; echo "$three"; read -d , -r upto <<< "a b,c"; echo "$upto"
mapfile -t -s 10 -n 5 -C "echo callback" -c 2 lines < nums.txt; echo "${lines[*]}"; while read -r k v; do declare "map_$k=$v"; done < kv.txt; echo "$map_k2"
exec 5< kv.txt; read -r -u 5 l1; read -r -u 5 l2; exec 5<&-; echo "$l1|$l2"; cat <<-EOF
	heredoc $((6 * 7)) $(echo cmd) ${arr[0]}
	EOF
cat <<"EOF"
quoted $HOME `x`
EOF
printf -v fmt "%05.1f|%-4s|%q|%(%Y-%m-%d)T" 3.14159 ab "a b\$" 1767225600; echo "$fmt"; printf "%b\n" "tab\there" "oct\0101"; echo $'"'"'ansi\x41\u263a'"'"'
'; }
sc_expansions() { B -O extglob -O globstar -c '
shopt -s extglob globstar nullglob dotglob; cd g; echo **/*.txt; echo !(*.txt|*.log); echo file+([0-9]); echo file@(1|22); echo *.@(TXT|log)
shopt -s nocaseglob; echo *.txt; shopt -u nocaseglob dotglob; echo **; cd ..; s="Hello, World of Bash"
echo "${s,,} ${s^^} ${s~} ${s//o/0} ${s/#Hello/Bye} ${s/%Bash/sh} ${s#*o} ${s##*o} ${s%o*} ${s%%o*} ${#s} ${s:7} ${s:7:5} ${s: -4} ${s:(-4):2}"
unset u; echo "${u:-def} ${u-def2} ${u:+alt} ${s:+alt}"; : ${v:=assigned}; echo "$v"; arr=(z y x w); echo "${arr[@]:1:2} ${!arr[@]} ${#arr[@]} ${arr[-1]}"
declare -A m=([one]=1 [two]=2 [three]=3); for k in $(printf "%s\n" "${!m[@]}" | sort); do printf "%s=%s " "$k" "${m[$k]}"; done; echo; echo "${m[@]@K}" | tr " " "\n" | sort | paste -sd" "
q="it'"'"'s \$x"; echo "${q@Q} ${q@U} ${q@L} ${q@u} ${q@a}"; e="a\tb"; echo "${e@E}"; declare -i n=5; echo "${n@A}"; declare -n ref=m; echo "nameref ${ref[two]}"
pre_a=1 pre_b=2; echo "${!pre_@}"; vn=s; echo "${!vn}"; echo {1..5} {a..e..2} {01..10..3} x{A,B}{1,2}; echo $(( (1 << 40) % 997 )) $(( 7 ** 3 )) $(( -7 / 2 )) $(( -7 % 3 )) $(( 0x10 | 0b11 )) 2>/dev/null
RANDOM=42; echo "$RANDOM $RANDOM $RANDOM"; echo "$((RANDOM % 100))"; [[ "abc123" =~ ^([a-z]+)([0-9]+)$ ]] && echo "${BASH_REMATCH[2]}-${BASH_REMATCH[1]}"; [[ $s == *World* && ! -z $s ]] && echo glob-match
'; }
sc_functions_recursion() { B -c '
fact() { (( $1 <= 1 )) && echo 1 || echo $(( $1 * $(fact $(( $1 - 1 ))) )); }; fact 20
ack() { local m=$1 n=$2; if ((m == 0)); then echo $((n + 1)); elif ((n == 0)); then ack $((m - 1)) 1; else ack $((m - 1)) $(ack $m $((n - 1))); fi; }; ack 2 3
depth() { local d=$1; ((d > 0)) && depth $((d - 1)) || echo "bottom ${#FUNCNAME[@]}"; }; depth 2000
FUNCNEST=50; deep() { deep; }; ( deep ) 2>&1 | head -1 | sed "s/.*deep: //"; unset FUNCNEST
counter() { local -n c=$1; c=$((c + 1)); }; cnt=0; for i in {1..100}; do counter cnt; done; echo $cnt
outer() { local x=outer; inner() { echo "dynamic scope sees $x"; }; inner; }; outer; declare -f fact | head -2; declare -F | wc -l
f2() { local -; set -e; false; echo not-reached; }; ( f2 ); echo "local - rc=$?"; compgen -W "alpha beta alpine" -- al; compgen -A function | sort; complete -W "x y" foo; complete -p foo
caller_test() { caller 0 | cut -d" " -f2; }; caller_test; echo "${BASH_VERSINFO[0]}"; getopts_test() { local OPTIND o; while getopts ":ab:c" o; do echo "opt $o ${OPTARG:-}"; done; }; getopts_test -a -b val -c -z
select v in one two three; do echo "selected $v"; break; done <<< "2"
'; }
sc_xtrace_posix_dash() { B -c 'PS4="+[\$LINENO] "; set -x; a=1; b=$((a + 2)); [ "$b" = 3 ] && echo yes; set +x' 2>&1
  B --posix -c 'echo "${BASH_VERSION:+bash} posix=$(set -o | grep -E "^posix" | tr -s " ")"; f() { echo posix-func; }; f; type f | head -1'
  B -n -c 'if then fi' 2>&1 | sed 's/^bash: //'; B -e -c 'false; echo no'; B -u -c 'echo $undefined_var' 2>&1 | sed 's/^bash: //'
  x dash -c 'a=1; f() { echo "dash $1 $a"; }; f arg; i=0; while [ $i -lt 5 ]; do i=$((i + 1)); done; echo $i; case x in x) echo case;; esac; echo $(( 3 * 4 )); printf "%s\n" a b | while read l; do echo "<$l>"; done; trap "echo dash exit" EXIT'
  x dash -c 'set -e; ( exit 3 ); echo no' ; echo "dash rc=$?"; x dash -c 'echo ${#HOME} ${HOME%/*} $(echo sub) `echo back`' | sed 's/^[0-9]* //;s#/[^ ]*#PATH#'; }
sc_interactive_pty() {   # bash -i on a pty: readline editing, history expansion, completion, job control
  printf 'echo first > h1.txt\nhistory | tail -1 | sed "s/^ *[0-9]* *//" > h2.txt\n!! >> h2.txt\necho ab\x01X\x05Y > h3.txt\necho -n > h4.txt; ls g/fi\t\t >> h4.txt\nsleep 0.2 &\nwait; jobs > h5.txt; fc -ln -1 > h6.txt\nbind -q beginning-of-line > h7.txt\nexit 3\n' > keys
  CV_PTY_IN=keys TERM=xterm xpty bash --norc --noprofile -i; echo "rc=$?"; for f in h1 h2 h3 h4 h5 h6 h7; do echo "== $f"; cat $f.txt 2>/dev/null | tr -d '\r' | sed 's/^[ \t]*//'; done; rm -f keys; }
sc_builtins_misc() { B -c '
printf "%s\n" b a c > u.txt; declare -a sorted; readarray -t sorted < <(sort u.txt); echo "${sorted[*]}"; let "z = 5 * 5"; echo $z; (( z > 20 )) && echo big
echo "$(( $(wc -l < nums.txt) / 3 ))"; test -d g -a -f kv.txt && echo tests; [ -n "" ] || echo empty; [[ -v z ]] && echo set; [[ 10 -gt 9 ]] && echo numeric; [[ b > a ]] && echo lex
shopt -s lastpipe; echo lastpipe | read -r lp; echo "$lp"; shopt -po errexit; set -o | grep -c on; enable -n echo; echo builtin-disabled 2>&1 | head -1; enable echo
pushd g >/dev/null; pushd a >/dev/null; dirs -v | sed "s#$PWD#X#;s#/[^ ]*#P#"; popd >/dev/null; popd >/dev/null; times | wc -l; type -a echo | head -2
alias ll="echo alias-expanded"; shopt -s expand_aliases; eval ll; ulimit -n; kill -l 15; kill -l | wc -l; printf "%d\n" "'"'"'A"; echo ${#BASH_ALIASES[@]}
s=0; for ((i = 0; i < 20000; i++)); do ((s += i % 7)); done; echo $s; str=""; for i in {1..500}; do str+="x"; done; echo ${#str}; IFS=, read -ra parts <<< "a,b,,c"; echo "${#parts[@]}"
'; }
