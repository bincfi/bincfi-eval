# SPDX-License-Identifier: BSD-2-Clause
# cover/vim.sh -- vim 9.1 (vim.basic: +python3 dynamic, +job/channel/timers, +spell, +iconv). binCFI's tests/apps
# runs vim -es with substitute, global delete, sort, copy, write. These reach Vim script (lambdas, closures,
# funcrefs as sort/map callbacks, JSON, blobs, exceptions), both regex engines, normal-mode editing (macros, text
# objects, visual block, gq, undo tree), syntax highlighting and :TOhtml, encodings through iconv, external
# filters and jobs with channel callbacks and timers, spell checking and :mkspell, diff mode, Python 3 through
# libpython (dlopen), quickfix/vimgrep/tags/helptags, folding, sessions, and the full-screen UI on a pty.
CV_PROGS=(/usr/bin/vim.basic)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash /usr/bin/sort /usr/bin/seq /usr/bin/wc /usr/bin/xxd /usr/bin/cat /usr/bin/tr /usr/bin/diff)
CV_MANIFESTS=(python3 gconv)

cv_setup() {
  cat > prog.c <<'EOF'
/* A C file for syntax highlighting and folding. */
#include <stdio.h>
#define MAX(a, b) ((a) > (b) ? (a) : (b))
struct point { int x, y; };
static int dist2(struct point p, struct point q)
{
	int dx = p.x - q.x, dy = p.y - q.y;   // comment
	return dx * dx + dy * dy;
}
int main(int argc, char **argv)
{
	struct point a = { 1, 2 }, b = { 4, 6 };
	const char *s = "string with \"escapes\" and \t tabs";
	for (int i = 0; i < argc; i++)
		printf("%d %s %c\n", i, argv[i], 'x');
	return MAX(dist2(a, b), 0x1F) == 25 ? 0 : 1;
}
EOF
  seq 1 5000 | awk '{print "line " $1 " " ($1 * 7919 % 1000) " word" ($1 % 13)}' > big.txt
  printf 'Teh quick brwon fox jumpd over teh lazy dgo.\nThis sentense has severl misteaks.\n' > spell.txt
  printf 'alpha\nbeta\ngamma\ndelta\n' > a.txt; printf 'alpha\nBETA\ngamma\nepsilon\ndelta\n' > b.txt
  mkdir -p doc; printf '*bce.txt*\tTest help\n\n*bce-intro*\nIntroduction to |bce-usage|.\n\n*bce-usage*\nUsage text.\n vim:tw=78:ft=help:\n' > doc/bce.txt
  printf 'dist2\tprog.c\t/^static int dist2/;"\tf\nmain\tprog.c\t/^int main/;"\tf\npoint\tprog.c\t/^struct point/;"\ts\n' > tags
  printf 'apple\nbanana\ncherry\nbcecustomword\n' > words.txt
}
V() { x vim.basic -Nu NONE -i NONE -n -es "$@"; local rc=$?; [ $rc = 0 ] || echo "[vim rc=$rc]"; }
VS() { cat > s.vim; V -S s.vim -c 'qa!' "$@"; cat out.txt 2>/dev/null; rm -f out.txt s.vim; }

sc_vimscript_core() {
  printf 'vim9script\ndef g:Vim9Sum(n: number): number\n  var s = 0\n  for i in range(n + 1)\n    s += i\n  endfor\n  return s\nenddef\nwritefile(g:out + ["vim9 " .. g:Vim9Sum(100), string(g:Vim9Sum->typename())], "out.txt")\n' > v9.vim
  VS <<'EOF'
let out = []
let l = range(1, 20)
call add(out, string(map(copy(l), {_, v -> v * v})[0:5]))
call add(out, string(filter(copy(l), 'v:val % 3 == 0')))
call add(out, string(sort(['pear', 'Fig', 'banana', 'kiwi', 'apple'], {a, b -> len(a) - len(b) ?? (a > b) - (a < b)})))
call add(out, string(sort([10, 2, 33, 4], 'n')) . ' ' . string(reverse(sort(['b', 'A', 'c'], 'i'))) . ' ' . string(uniq(sort([3, 1, 3, 2, 1]))))
call add(out, string(reduce(l, {acc, v -> acc + v}, 0)) . ' ' . string(max(l)) . ' ' . string(min(l)) . ' ' . string(count(l, 5)) . ' ' . string(index(l, 7)))
function! MakeCounter() abort
  let st = {'n': 0}
  function! st.inc() dict
    let self.n += 1
    return self.n
  endfunction
  return st
endfunction
let c = MakeCounter() | call c.inc() | call c.inc()
call add(out, 'counter ' . c.inc())
function! Fib(n) abort
  return a:n < 2 ? a:n : Fib(a:n - 1) + Fib(a:n - 2)
endfunction
call add(out, 'fib ' . Fib(20))
let F = function('printf', ['%s-%s'])
call add(out, F('a', 'b') . ' ' . call('toupper', ['call']) . ' ' . funcref('Fib')(10))
let Adder = {x -> {y -> x + y}}
call add(out, 'closure ' . Adder(3)(4))
let d = {'b': [1, {'c': 'é中'}], 'a': v:true, 'n': v:null, 'f': 1.5}
let j = json_encode(d)
call add(out, j . ' ' . string(json_decode(j) == d) . ' ' . js_encode({'k': 1}))
call add(out, printf('%5.2f|%-4s|%x|%o|%e|%c|%S', 3.14159, 'ab', 255, 8, 12345.678, 65, 'wide'))
call add(out, string(str2float('1e-3') * 1000) . ' ' . string(sqrt(2)) . ' ' . string(pow(2, 0.5)) . ' ' . string(fmod(10.5, 3)) . ' ' . string(round(-2.5)) . ' ' . string(atan2(1, 1)) . ' ' . string(float2nr(1.0e10)))
call add(out, string(str2nr('0x1f', 16)) . ' ' . string(str2nr('0b101', 2)) . ' ' . string(and(0xff, 0x0f)) . ' ' . string(xor(5, 3)) . ' ' . string(5 / 2) . ' ' . string(-7 % 3) . ' ' . string(5.0 / 2))
let b = 0zDEADBEEF
call add(out, string(b[1:2]) . ' ' . string(len(b)) . ' ' . string(blob2list(b)) . ' ' . string(list2blob([1, 2, 255])))
call add(out, substitute('hello world', '\(\w\+\) \(\w\+\)', '\2 \1', '') . ' ' . substitute('a1b22c333', '\d\+', '\=len(submatch(0))', 'g'))
call add(out, string(matchlist('key=value;x', '\(\w\+\)=\(\w\+\)')[1:2]) . ' ' . string(split('a,b,,c', ',', 1)) . ' ' . join(['x', 'y'], '-') . ' ' . tr('hello', 'el', 'ip') . ' ' . repeat('ab', 3))
call add(out, strcharpart('日本語テキスト', 2, 3) . ' ' . strchars('日本語') . ' ' . strlen('日本語') . ' ' . strdisplaywidth('日本語') . ' ' . toupper('éa') . ' ' . string(char2nr('€')) . ' ' . nr2char(0x263A) . ' ' . iconv('é', 'utf-8', 'latin1') ==# "\xe9")
try
  throw 'custom-error'
catch /custom/
  call add(out, 'caught ' . v:exception)
finally
  call add(out, 'finally')
endtry
try
  call nonexistent#function()
catch /E117/
  call add(out, 'E117 caught')
endtry
call add(out, trim(execute('echo "from execute"')) . ' ' . string(has('python3')) . string(has('job')) . string(exists('*json_encode')) . ' ' . string(type([])) . string(type({})) . string(type(1.0)))
call add(out, string(sha256('abc')) . ' ' . string(rand(srand(42)) % 1000) . ' ' . string(getcharsearch()) . ' ' . string(range(10, 0, -3)) . ' ' . string(extend({'a': 1}, {'b': 2})) . ' ' . string(items({'z': 26})))
let g:out = out
source v9.vim
EOF
  rm -f v9.vim; }
sc_regex_engines() { VS big.txt <<'EOF'
let out = []
for eng in [1, 2]
  let pats = ['\v(\d+) (\d+) word1[0-2]>', '\(line\)\@<= \d\+ \d\{3}', 'word\(1\|2\)\@=\d', '\v^line (\d)(\d)\2\1>', 'line \zs\d\+\ze 9', '\v(a|b|c|d|e|f|g|h|i|j)+word', '\%(\d\+\s\)\{2}word\d\{-1,}$', '\c LINE \d\{4}', '[[:digit:]]\+\s[[:alnum:]]\{5}\s', '\_s\+line 42\>']
  for p in pats
    let g:pat = '\%#=' . eng . p
    call add(out, eng . ' ' . p . ' ' . len(filter(getline(1, '$'), 'v:val =~# g:pat')))
  endfor
endfor
%s/\v^line (\d+) (\d+)/\=printf('L%05d:%03d', submatch(1), submatch(2) * 2)/
g/word0$/s/$/ <zero>/
v/word[0-3]$/d
call add(out, string(line('$')) . ' ' . getline(1) . ' ' . getline('$'))
g/^L\d*[13579]:/m0
call add(out, getline(1) . ' | ' . getline(2))
sort /L\d\+:/ n
call add(out, getline(1) . ' | ' . getline('$'))
%s/\(\d\)\(\d\)/\2\1/ge
call add(out, getline(3) . ' ' . string(searchcount({'pattern': 'word1', 'maxcount': 0}).total))
call writefile(out, 'out.txt')
EOF
}
sc_normal_editing() { printf 'one two three\nfour "five six" seven\n(alpha [beta] gamma)\n0x0f 41 -3 a\n\nparagraph line one\nparagraph line two\n' > n.txt
  VS n.txt <<'EOF'
set nrformats=hex,alpha textwidth=20 noautoindent shiftwidth=4 expandtab
normal! gg0wdiw
normal! jf"ci"replaced
normal! jf[di[
normal! j0
exe "normal! 5\<C-a>w10\<C-a>w\<C-x>w\<C-a>"
normal! G
exe "normal! ggqaA!\<Esc>jq"
normal! 2@a
exe "normal! gg0\<C-v>2jIBLK \<Esc>"
normal! 6Ggqip
normal! gg>>j<<
normal! ggyyGp
normal! u
normal! u
normal! u
exe "normal! \<C-r>"
undo 0
redo
earlier 2
later 1
normal! gg~~~
normal! G$xx.
let @x = 'register x'
normal! "xP
call writefile(getline(1, '$') + [string(undotree().seq_last), string(len(undotree().entries)), getreg('a')], 'out.txt')
EOF
}
sc_syntax_tohtml() { VS prog.c <<'EOF'
set nocompatible
filetype plugin indent on
syntax on
set ft=c
let ids = []
for lnum in range(1, line('$'))
  call add(ids, join(map(range(1, col([lnum, '$']) - 1), {_, c -> synIDattr(synIDtrans(synID(lnum, c, 1)), 'name')})->uniq(), ','))
endfor
runtime plugin/tohtml.vim
let g:html_no_progress = 1
let g:html_number_lines = 1
let g:html_use_css = 1
TOhtml
w! prog.html
quit!
normal! gg=G
call writefile(ids + [string(line('$')), &filetype, &cindent ? 'cindent' : 'no'], 'out.txt')
EOF
  grep -c '<span' prog.html; sed -n '/<pre/,/<\/pre/p' prog.html | md5sum; grep -o 'class="[A-Za-z]*"' prog.html | sort | uniq -c; rm -f prog.html; }
sc_encodings() { VS <<'EOF'
call setline(1, ['café naïve €', '日本語 テキスト', 'Привет мир', 'ελληνικά'])
for e in ['latin1', 'cp1252', 'utf-16le', 'utf-16', 'utf-32', 'euc-jp', 'sjis', 'koi8-r', 'cp1251', 'iso-8859-7', 'gb18030', 'big5']
  exe 'silent! w! ++enc=' . e . ' ++bad=? enc_' . e . '.txt'
endfor
set fileformat=dos bomb fileencoding=utf-8
w! dos_bom.txt
set fileformat=mac nobomb
w! mac.txt
enew!
e ++enc=euc-jp ++ff=unix enc_euc-jp.txt
let l2 = getline(2)
e ++enc=koi8-r enc_koi8-r.txt
let l3 = getline(3)
e ++bin enc_utf-16le.txt
let bl = string(getline(1)[0:5] ==# "c\0a\0f\0")
e dos_bom.txt
call writefile([l2, l3, bl, &fileformat, &bomb ? 'bomb' : 'nobomb', &fileencoding], 'out.txt')
EOF
  for f in enc_*.txt dos_bom.txt mac.txt; do echo "$f $(wc -c < $f) $(md5sum < $f | cut -c1-12)"; done; }
sc_filters_jobs() { VS <<'EOF'
call setline(1, ['30', '4', '100', '7', '25'])
%!sort -n
let sorted = getline(1, '$')
$r !seq 3
.,$w !wc -l > wc.txt
let sys = system('echo from system; exit 3') . v:shell_error
let lst = systemlist('printf "a\nb\nc\n"')
%!xxd
let hex = getline(1)
%!xxd -r
let res = []
function! OnOut(ch, msg) abort
  call add(g:res, 'out:' . a:msg)
endfunction
let job = job_start(['sh', '-c', 'echo job line 1; echo job line 2; exit 4'], {'out_cb': 'OnOut', 'exit_cb': {j, s -> add(g:res, 'exit:' . s)}})
let tries = 0
while job_status(job) ==# 'run' && tries < 100
  sleep 20m
  let tries += 1
endwhile
sleep 100m
let ticks = []
let t = timer_start(10, {id -> add(g:ticks, id > 0)}, {'repeat': 3})
sleep 200m
let echo = job_start(['cat'], {'mode': 'nl'})
let ch = job_getchannel(echo)
call ch_sendraw(ch, "round trip\n")
let reply = ch_read(ch, {'timeout': 2000})
call job_stop(echo)
call writefile(sorted + [getline('$'), sys, string(lst), hex] + sort(res) + [string(len(ticks)), reply], 'out.txt')
EOF
  cat wc.txt; rm -f wc.txt; }
sc_spell() { VS spell.txt <<'EOF'
set spell spelllang=en
let bad = []
for lnum in [1, 2]
  call cursor(lnum, 1)
  let col = 0
  while 1
    let [w, kind] = spellbadword(getline(lnum)[col:])
    if w == '' | break | endif
    call add(bad, w . ':' . kind . ':' . join(spellsuggest(w, 3), '/'))
    let col = stridx(getline(lnum), w, col) + len(w)
  endwhile
endfor
mkspell! bce words.txt
set spelllang=bce
let custom = spellbadword('bcecustomword notaword')
call writefile(bad + [string(custom)], 'out.txt')
EOF
  ls bce.*; }
sc_diff_mode() { VS <<'EOF'
set diffopt=internal,filler,algorithm:histogram,indent-heuristic
e a.txt
diffthis
vsplit b.txt
diffthis
let hl = []
for l in range(1, 6)
  call add(hl, l . ':' . diff_hlID(l, 1))
endfor
let filler = diff_filler(3)
wincmd w
normal! gg]c
let first_change = line('.')
diffget
let got = getline(1, '$')
call writefile(hl + [string(filler), string(first_change)] + got, 'out.txt')
EOF
}
sc_python3() { VS <<'EOF'
py3 << PYEOF
import vim, json, re, math, sqlite3, collections, hashlib, zlib
buf = vim.current.buffer
buf[:] = ["line %d %s" % (i, hashlib.md5(str(i).encode()).hexdigest()[:8]) for i in range(200)]
db = sqlite3.connect(":memory:")
db.execute("create table t(x)")
db.executemany("insert into t values (?)", [(i,) for i in range(100)])
s = db.execute("select sum(x) from t").fetchone()[0]
c = collections.Counter(l.split()[2][0] for l in buf)
vim.vars["pyres"] = [str(s), json.dumps(sorted(c.items())[:4]), str(math.factorial(25)), str(len(zlib.compress(b"x" * 10000))), str(len(buf))]
vim.command("let g:from_py = 'set by python'")
w = vim.current.window
w.cursor = (10, 3)
vim.vars["cursor"] = str(w.cursor)
PYEOF
let r = py3eval('[x ** 2 for x in range(5)]')
call writefile(g:pyres + [g:from_py, g:cursor, string(r), py3eval('vim.eval("1 + 2")'), pyxeval('str(2 ** 100)')], 'out.txt')
EOF
}
sc_quickfix_tags_help() { VS prog.c <<'EOF'
vimgrep /\<int\>/gj prog.c big.txt
let qf = map(getqflist(), {_, e -> bufname(e.bufnr) . ':' . e.lnum . ':' . e.col})
cfirst | cnext
let pos = line('.')
lvimgrep /word12/j big.txt
let ll = len(getloclist(0))
set tags=./tags
tag dist2
let t1 = line('.')
let tl = map(taglist('^p'), 'v:val.name . "/" . v:val.kind')
helptags doc
let ht = readfile('doc/tags')
call setqflist([], ' ', {'lines': ['prog.c:3:1: warning: test', 'big.txt:10: error: x'], 'efm': '%f:%l:%c: %m,%f:%l: %m'})
let parsed = map(getqflist(), {_, e -> e.lnum . ':' . e.text})
call writefile(qf[0:5] + [string(len(qf)), string(pos), string(ll), string(t1)] + tl + ht + parsed, 'out.txt')
EOF
}
sc_folds_session_misc() { VS prog.c <<'EOF'
set foldmethod=indent
let f1 = [foldclosed(7), foldclosedend(7), foldlevel(7)]
set foldmethod=marker foldmarker={,}
let f2 = [foldlevel(6), foldclosedend(6)]
set foldmethod=expr foldexpr=getline(v:lnum)=~'^\\s'?1:0
let f3 = map(range(1, line('$')), 'foldlevel(v:val)')
set noexpandtab tabstop=8
retab! 4
let rt = getline(7)
%center 60
let ce = getline(1)
%left
1,5sort! /\w\+/ r
let so = getline(1, 5)
%s/\<\(int\|char\)\>/\U&/g
let up = getline(5)
mksession! sess.vim
call writefile([string(f1), string(f2), string(f3), rt, ce] + so + [up, string(len(readfile('sess.vim')) > 10)], 'out.txt')
EOF
  rm -f sess.vim; }
sc_ui_pty() {   # the full-screen UI: insert, completion, search, substitute, write, quit
  printf 'ihello world\x1bo\x0e\x1b:%%s/world/there/\r/hel\rx:w ui.txt\r:q!\r' > keys
  TERM=xterm CV_PTY_IN=keys xpty vim.basic -Nu NONE -i NONE -n; echo "rc=$?"; cat ui.txt; rm -f keys; }
