# SPDX-License-Identifier: BSD-2-Clause
# cover/gcc.sh -- GCC 13 (the gcc/g++ drivers, cc1, cc1plus, collect2, lto1, lto-wrapper; cpp, gcov). Heavy: cc1 and
# cc1plus have 18-30 MB of code. Not in binCFI's suite. The compiler proper runs as followed children of the
# driver. C at several optimization levels, C++ with templates/STL/exceptions/lambdas/coroutines, LTO, OpenMP,
# -save-temps, preprocessing and dependency output, diagnostics (text, JSON, fix-its), tree dumps, and gcov.
# The objects are compared through their disassembly (-frandom-seed makes them reproducible).
CV_PROGS=(/usr/bin/x86_64-linux-gnu-gcc-13 /usr/bin/x86_64-linux-gnu-g++-13 /usr/libexec/gcc/x86_64-linux-gnu/13/cc1 /usr/libexec/gcc/x86_64-linux-gnu/13/cc1plus
          /usr/libexec/gcc/x86_64-linux-gnu/13/collect2 /usr/libexec/gcc/x86_64-linux-gnu/13/lto1 /usr/libexec/gcc/x86_64-linux-gnu/13/lto-wrapper /usr/bin/x86_64-linux-gnu-gcov-13 /usr/bin/x86_64-linux-gnu-cpp-13)
CV_PREWARM=(/usr/bin/as /usr/bin/ld.bfd /usr/bin/ld.gold /usr/bin/x86_64-linux-gnu-ld.bfd /usr/bin/x86_64-linux-gnu-as /usr/bin/dash)
CV_MANIFESTS=("/usr/libexec/gcc/x86_64-linux-gnu/13/liblto_plugin.so" "/usr/lib/x86_64-linux-gnu/bfd-plugins/*.so")
CV_TIMEOUT=1200
cv_setup() {
  cat > a.c <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <complex.h>
#include <stdatomic.h>
typedef struct { double x, y; } vec;
static vec add(vec a, vec b) { return (vec){ a.x + b.x, a.y + b.y }; }
static int cmp(const void *a, const void *b) { return *(const int *)a - *(const int *)b; }
__attribute__((noinline)) unsigned long fib(unsigned n) { unsigned long a = 0, b = 1; while (n--) { unsigned long t = a + b; a = b; b = t; } return a; }
int vla_sum(int n) { int v[n]; for (int i = 0; i < n; i++) v[i] = i * i; int s = 0; for (int i = 0; i < n; i++) s += v[i]; return s; }
#define MAX(a, b) ({ __typeof__(a) _a = (a), _b = (b); _a > _b ? _a : _b; })
int main(void) {
  int arr[64]; for (int i = 0; i < 64; i++) arr[i] = (i * 7919) % 101; qsort(arr, 64, sizeof *arr, cmp);
  vec v = add((vec){1, 2}, (vec){3, 4}); double complex z = cexp(I * M_PI); _Atomic int at = 0; atomic_fetch_add(&at, 5);
  char buf[64]; snprintf(buf, sizeof buf, "%s-%d", "gen", MAX(3, 9));
  printf("%d %d %g %g %.3f %lu %d %s %d\n", arr[0], arr[63], v.x, v.y, creal(z), fib(90), vla_sum(100), buf, at);
  return 0; }
EOF
  cat > b.cc <<'EOF'
#include <algorithm>
#include <coroutine>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <numeric>
#include <optional>
#include <ranges>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <variant>
#include <vector>
template <typename T> concept Number = std::is_arithmetic_v<T>;
template <Number T> T sum(const std::vector<T> &v) { return std::accumulate(v.begin(), v.end(), T{}); }
template <int N> struct Fact { static constexpr long value = N * Fact<N - 1>::value; }; template <> struct Fact<0> { static constexpr long value = 1; };
struct Gen { struct promise_type { int cur; Gen get_return_object() { return Gen{std::coroutine_handle<promise_type>::from_promise(*this)}; } std::suspend_always initial_suspend() { return {}; }
  std::suspend_always final_suspend() noexcept { return {}; } std::suspend_always yield_value(int v) { cur = v; return {}; } void return_void() {} void unhandled_exception() { throw; } };
  std::coroutine_handle<promise_type> h; ~Gen() { if (h) h.destroy(); } bool next() { h.resume(); return !h.done(); } int value() const { return h.promise().cur; } };
Gen counter(int n) { for (int i = 0; i < n; i++) co_yield i * i; }
struct Base { virtual ~Base() = default; virtual std::string name() const = 0; }; struct Der : Base { std::string name() const override { return "Der"; } };
int main() {
  std::vector<int> v(20); std::iota(v.begin(), v.end(), 1); auto even = v | std::views::filter([](int x) { return x % 2 == 0; }) | std::views::transform([](int x) { return x * x; });
  std::vector<int> ev(even.begin(), even.end()); std::map<std::string, int> m; for (auto w : {"a", "bb", "a", "ccc", "bb", "a"}) m[w]++;
  std::variant<int, std::string> var = std::string("variant"); std::optional<int> opt = 42; std::unique_ptr<Base> b = std::make_unique<Der>();
  std::regex re(R"((\w+)@(\w+)\.com)"); std::smatch sm; std::string mail = "user@example.com"; std::regex_search(mail, sm, re);
  int s = 0; Gen g = counter(6); while (g.next()) s += g.value(); std::ostringstream os;
  try { throw std::runtime_error("boom"); } catch (const std::exception &e) { os << e.what(); }
  std::function<int(int)> f = [&](int n) { return n < 2 ? n : f(n - 1) + f(n - 2); };
  std::cout << sum(v) << " " << ev.back() << " " << m["a"] << " " << std::get<std::string>(var) << " " << *opt << " " << b->name() << " " << sm[2] << " " << s << " " << os.str() << " " << f(20) << " " << Fact<15>::value << "\n"; }
EOF
  printf 'int helper(int x) { return x * 3 + 1; }\n' > l1.c; printf 'int helper(int);\n#include <stdio.h>\nint main(void) { int s = 0; for (int i = 0; i < 1000; i++) s += helper(i); printf("%%d\\n", s); return 0; }\n' > l2.c
  printf '#include <omp.h>\n#include <stdio.h>\nint main(void) { long s = 0;\n#pragma omp parallel for reduction(+:s) num_threads(4)\nfor (int i = 0; i < 1000000; i++) s += i %% 7;\nprintf("%%ld\\n", s); return 0; }\n' > omp.c
  printf '#include <stdio.h>\nint main(void) { int x; unsigned u = -1; char *p = 0; printf("%%d\\n", x); if (u < 0) return 1; return p[0] == 1 ? 2 : 0 }\n' > warn.c
  printf '#include <stdio.h>\nint main(int argc, char **argv) { int s = 0; for (int i = 0; i < argc * 10; i++) { if (i %% 3) s += i; else s -= 1; } printf("%%d\\n", s); return 0; }\n' > cov.c; }
CC=/usr/bin/x86_64-linux-gnu-gcc-13 CXX=/usr/bin/x86_64-linux-gnu-g++-13
Cc() { x "$@" -frandom-seed=bce 2>&1 | sed "s#$PWD#WORK#g"; echo "[rc=${PIPESTATUS[0]}]"; }
Dis() { objdump -d --no-show-raw-insn "$1" | tail -n +4 | sed -E 's/^ *[0-9a-f]+:\t//' | md5sum | cut -c1-12; }
sc_c_levels() { local o; for o in -O0 -O1 -O2 -O3 -Os -Og "-O2 -march=x86-64-v3" "-O3 -ffast-math -funroll-loops" "-O2 -fPIC -fstack-protector-strong -D_FORTIFY_SOURCE=2"; do
    Cc $CC $o -std=gnu17 -c a.c -o a.o; echo "$o $(Dis a.o)"; done; Cc $CC -O2 a.c -o a.out -lm; ./a.out; Cc $CC -O2 -g -c a.c -o ag.o; readelf --debug-dump=info ag.o | grep -c DW_TAG_subprogram; }
sc_cxx_modern() { Cc $CXX -std=c++20 -O2 b.cc -o b.out; ./b.out; Cc $CXX -std=c++20 -O0 -g -c b.cc -o b0.o; nm -C b0.o | grep -c ' [TW] '; Cc $CXX -std=c++20 -O2 -fno-exceptions -fsyntax-only b.cc 2>&1 | head -3
  Cc $CXX -std=c++17 -O1 -c b.cc -o b17.o 2>&1 | grep -c error; Cc $CXX -std=c++20 -O3 -flto=auto -fno-fat-lto-objects -c b.cc -o bl.o; Cc $CXX -std=c++20 -O3 -flto=auto bl.o -o bl.out; ./bl.out; }
sc_lto_omp_temps() { Cc $CC -O2 -flto -c l1.c -o l1.o; Cc $CC -O2 -flto -c l2.c -o l2.o; Cc $CC -O2 -flto l1.o l2.o -o lto.out; ./lto.out; nm lto.out | grep -c helper; Cc $CC -O2 -flto=4 -flto-partition=one l1.c l2.c -o lto2.out; ./lto2.out
  Cc $CC -O2 -fuse-linker-plugin -flto -fuse-ld=gold l1.c l2.c -o gold.out; ./gold.out; Cc $CC -fopenmp -O2 omp.c -o omp.out; ./omp.out; Cc $CC -O2 -save-temps=obj -c a.c -o st.o; ls st.* a.i a.s 2>/dev/null; grep -c '^main:' st.s 2>/dev/null
  Cc $CC -O2 -S a.c -o - | grep -c -E '^\s+(call|jmp)'; Cc $CC -O2 -S -masm=intel -fverbose-asm a.c -o - | grep -c '#'; }
sc_preprocess_diag() { Cc $CC -E -dM a.c | sort | md5sum; Cc $CC -E a.c | grep -c '^#'; Cc $CC -M -MP a.c | sed 's/ \\$//' | head -4; Cc $CC -MMD -MF a.d -c a.c -o /dev/null; cat a.d | head -2
  x /usr/bin/x86_64-linux-gnu-cpp-13 -P -DX=5 <<< 'X + __LINE__ #x'; Cc $CC -Wall -Wextra -O2 -c warn.c -o /dev/null -fdiagnostics-color=never; Cc $CC -fdiagnostics-format=json -c warn.c -o /dev/null | head -c 300; echo
  Cc $CC -Wall -fdiagnostics-parseable-fixits -c warn.c -o /dev/null | grep -c fix-it; Cc $CC -O2 -fdump-tree-optimized -c a.c -o /dev/null; ls *.optimized | head -2; grep -c ';;' a.c.*optimized 2>/dev/null
  Cc $CC -fanalyzer -c warn.c -o /dev/null | grep -c -E 'warning|note'; Cc $CC -v -c l1.c -o /dev/null 2>&1 | grep -E '^(Target|Thread model|gcc version)'; Cc $CC --help=optimizers | wc -l; Cc $CC -Q --help=target | grep -c enabled; }
sc_gcov() { Cc $CC --coverage -O0 cov.c -o cov.out; ./cov.out a b > /dev/null; x /usr/bin/x86_64-linux-gnu-gcov-13 -b -c cov.c 2>&1 | grep -v -E "Creating|^$"; grep -E '^\s+[0-9#-]+:' cov.c.gcov | head -12
  x /usr/bin/x86_64-linux-gnu-gcov-13 -j cov.c 2>&1 | head -2; ls *.gcov* | head; }
