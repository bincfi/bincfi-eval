# SPDX-License-Identifier: BSD-2-Clause
# cover/gdb.sh -- gdb 15 (Python, readline, libbfd, libopcodes, guile? no). binCFI's tests/apps analyses a C++
# program statically (expressions, ptype, info scope/line, Python). These debug running programs: breakpoints,
# backtraces, finish/return, watchpoints, catchpoints (throw, syscall, signal), threads, core files from the
# inferior, the Python API (frame walks, pretty printers, events), disassembly, and the TUI-less CLI options.
# The inferior is not protected (CV_NOPREWARM): protected gdb exec-follows into it unprotected, as deployed.
CV_PROGS=(/usr/bin/gdb)
CV_PREWARM=(/usr/bin/dash /usr/bin/bash)
CV_MANIFESTS=(python3)
CV_NOPREWARM=('*/work/*' '*/tmp/*')
CV_TIMEOUT=500
cv_setup() {
  cat > t.c <<'EOF'
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
struct node { int key; char name[16]; struct node *next; };
volatile int watched = 0;
int depth(int n) { if (n == 0) { watched = 7; return 0; } return 1 + depth(n - 1); }
struct node *build(int n) { struct node *h = NULL; for (int i = 0; i < n; i++) { struct node *x = calloc(1, sizeof *x); x->key = i * 10; snprintf(x->name, sizeof x->name, "node%d", i); x->next = h; h = x; } return h; }
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER; static pthread_cond_t cv = PTHREAD_COND_INITIALIZER, cm = PTHREAD_COND_INITIALIZER; static int ready, go; __attribute__((noinline)) void all_ready(void) { __asm__ volatile(""); } void *thr(void *arg) { long id = (long)arg; pthread_mutex_lock(&mu); ready++; pthread_cond_signal(&cm); while (!go) pthread_cond_wait(&cv, &mu); pthread_mutex_unlock(&mu); volatile long s = 0; for (long i = 0; i < 1000 * (id + 1); i++) s += i; return (void *)s; }
void handler(int sig) { watched = sig; }
int main(int argc, char **argv) {
  struct node *list = build(5); int d = depth(4);
  pthread_t t[3]; for (long i = 0; i < 3; i++) pthread_create(&t[i], NULL, thr, (void *)i); pthread_mutex_lock(&mu); while (ready < 3) pthread_cond_wait(&cm, &mu); all_ready(); go = 1; pthread_cond_broadcast(&cv); pthread_mutex_unlock(&mu); for (int i = 0; i < 3; i++) pthread_join(t[i], NULL);
  signal(SIGUSR1, handler); raise(SIGUSR1); write(1, "done\n", 5);
  if (argc > 1 && strcmp(argv[1], "crash") == 0) { int *p = NULL; *p = d; }
  printf("%d %s %d\n", d, list->name, watched); return 0; }
EOF
  cat > e.cc <<'EOF'
#include <stdexcept>
#include <string>
#include <vector>
#include <map>
#include <cstdio>
struct Item { std::string name; std::vector<int> vals; };
int thrower(int x) { if (x > 2) throw std::runtime_error("too big: " + std::to_string(x)); return x; }
int main() { std::map<std::string, Item> m; m["a"] = {"alpha", {1, 2, 3}}; m["b"] = {"beta", {4}}; int ok = 0;
  for (int i = 0; i < 5; i++) { try { ok += thrower(i); } catch (const std::exception &e) { std::printf("caught %s\n", e.what()); } }
  std::printf("%d %zu\n", ok, m.size()); return 0; }
EOF
  gcc -g -O0 -pthread t.c -o t; g++ -g -O0 e.cc -o e
  cat > pp.py <<'EOF'
import gdb
class NodePrinter:
    def __init__(self, v): self.v = v
    def to_string(self): return "node(key=%d, name=%s)" % (int(self.v["key"]), self.v["name"].string())
def lookup(v):
    if str(v.type.strip_typedefs()) == "struct node": return NodePrinter(v)
gdb.pretty_printers.append(lookup)
stops = []
gdb.events.stop.connect(lambda ev: stops.append(type(ev).__name__))
class Walk(gdb.Command):
    def __init__(self): super().__init__("walkframes", gdb.COMMAND_USER)
    def invoke(self, arg, tty):
        f = gdb.newest_frame(); out = []
        while f is not None:
            out.append("%s:%s" % (f.name(), f.find_sal().line)); f = f.older()
        print(" <- ".join(out))
Walk()
EOF
}
# gdb's first `run` forks a child that executes `push <non-executable page>; ret` on purpose (linux_ptrace_test_ret_to_nx,
# gdb/nat/linux-ptrace.c) to learn how the kernel reports it; binCFI's shadow stack stops that child (SIGABRT, a
# VIOLATION in a throwaway process: CET would stop it too) and gdb warns once. The warning is dropped here, so that the
# rest of gdb's behaviour is compared (expected/cover.known).
GDB() { x gdb -nx -q -batch -iex 'set debuginfod enabled off' -iex 'set auto-load safe-path /' "$@" 2>&1 | sed -E '/^warning: linux_ptrace_test_ret_to_nx: /d; s/0x[0-9a-f]{6,}/ADDR/g; s/process [0-9]+/process N/g; s/Thread 0x[0-9a-f]+ \(LWP [0-9]+\)/Thread T/g; s/LWP [0-9]+/LWP N/g; s/\[New Thread[^]]*\]//; s/\[Thread [^]]*exited[^]]*\]//' | grep -v -E '^\s*$|^Using host libthread_db|^\[Thread debugging using libthread_db|Download failed'; }
sc_breakpoints_bt() { GDB -ex 'break depth if n == 1' -ex run -ex bt -ex 'info frame' -ex 'up 2' -ex 'info locals' -ex 'p n' -ex finish -ex 'return' -ex 'info breakpoints' -ex 'delete' -ex 'tbreak build' -ex 'continue' -ex 'kill' --args ./t
  GDB -ex 'break t.c:16' -ex run -ex 'p *list' -ex 'p list->next->name' -ex 'p/x list->key' -ex 'ptype struct node' -ex 'p sizeof(struct node)' -ex 'x/4dw &list->key' -ex 'p $_siginfo' -ex 'set var watched = 99' -ex 'p watched' -ex 'call depth(3)' -ex continue ./t; }
sc_watch_catch_signals() { GDB -ex 'break main' -ex run -ex 'watch watched' -ex continue -ex continue -ex 'info watchpoints' -ex 'delete' -ex 'catch syscall write' -ex continue -ex 'info registers rip' -ex 'delete' -ex 'handle SIGUSR1 stop print' -ex continue -ex continue ./t | sed 's/rip *ADDR.*/rip/'
  GDB -ex run -ex 'bt 3' -ex 'p $_siginfo.si_signo' -ex 'info signals SIGSEGV' --args ./t crash; GDB -ex 'catch throw' -ex 'catch catch' -ex run -ex 'bt 2' -ex continue -ex continue -ex 'info breakpoints' ./e | grep -v -E 'libstdc|/usr/lib'; }
sc_threads_core() {  # all_ready: main holds the lock, the three threads wait on the condition (no race in what gdb sees)
  GDB -ex 'break all_ready' -ex run -ex 'info threads' -ex 'thread apply all bt 8' -ex 'p ready' -ex 'thread 3' -ex 'frame function thr' -ex 'p id' -ex 'thread 1' -ex 'set scheduler-locking step' -ex stepi -ex finish -ex 'delete' -ex continue ./t \
    | sed -E '/^#[0-9]+ /{/ at t\.c:/!d; s/^#[0-9]+ +(ADDR in )?/#. /}; s/^(  [0-9]+ +Thread ADDR \(LWP N\) "t") .*/\1 (waiting)/; /^warning: [0-9]+\t/d'
  GDB -ex run -ex 'generate-core-file core.t' --args ./t crash > /dev/null; ls core.t > /dev/null 2>&1 && echo core-written; GDB -ex 'bt 2' -ex 'p d' -ex 'info sharedlibrary' ./t core.t | grep -v -E '^ADDR|^From|/lib' | head -10; rm -f core.t; }
sc_python_api() { GDB -ex 'source pp.py' -ex 'break depth if n == 0' -ex run -ex walkframes -ex 'frame 4' -ex 'p *list' -ex 'p list->next' -ex 'python print(stops)' \
    -ex 'python f = gdb.selected_frame(); print(f.name(), f.function().symtab.filename, [s.name for s in f.block()][:4])' \
    -ex 'python v = gdb.parse_and_eval("list"); n = 0' -ex 'python while v != 0: n += 1; v = v["next"]' -ex 'python print("nodes", n)' \
    -ex 'python print(gdb.lookup_type("struct node").fields()[1].name, gdb.lookup_type("struct node").sizeof)' -ex 'python gdb.execute("info line depth"); print(len(gdb.execute("disassemble depth", to_string=True).splitlines()) > 5)' ./t
  GDB -ex 'break e.cc:12' -ex run -ex 'p m' -ex 'p m["a"].vals' -ex 'p m.size()' -ex 'ptype Item' -ex 'info vtbl std::runtime_error' -ex 'whatis m' ./e | grep -v '/usr/lib'; }
sc_static_disasm_misc() { GDB -ex 'disassemble /r depth' ./t | sed -E 's/<\+[0-9]+>.*\t/ /' | md5sum; GDB -ex 'disassemble /s main' ./e | wc -l | awk '{print ($1 > 20)}'; GDB -ex 'info functions ^de' -ex 'info variables watched' -ex 'info types node' -ex 'info scope depth' -ex 'info source' ./t | grep -v -E '^Current|^Located|Compiled|Producer|^Contains'
  GDB -ex 'list depth' -ex 'info line 9' -ex 'p 1.0 / 3' -ex 'p sizeof(long double)' -ex 'p "str" "cat"' -ex 'p $_strlen("hello")' -ex 'output 5*5' -ex 'echo \n' -ex 'printf "%d %s\n", 42, "fmt"' -ex 'p/t 10' -ex 'p/c 65' -ex 'p (char)66' ./t
  GDB -ex 'set logging file gdb.log' -ex 'set logging enabled on' -ex 'show version' -ex 'set logging enabled off' ./t > /dev/null; head -1 gdb.log | cut -c1-20; GDB -ex 'info nosuchcmd' ./t; GDB -ex 'p nosuchvar' ./t; GDB ./nonexistent | head -1; }
