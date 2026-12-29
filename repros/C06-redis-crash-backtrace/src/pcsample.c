/* SPDX-License-Identifier: BSD-2-Clause */
/* In-process sampling profiler in miniature (what gperftools' CPU profiler, Go's and Rust's pprof-style
 * profilers, and crash handlers do): a SIGPROF handler records the interrupted PC from the ucontext,
 * then the program names each sample with dladdr(). Original: the samples land in hot_loop(). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/time.h>
#include <ucontext.h>
#define N 400
static void *pcs[N];
static volatile int n;
static void on_prof(int s, siginfo_t *si, void *uc) {
  (void)s; (void)si;
  if (n < N) pcs[n++] = (void *)((ucontext_t *)uc)->uc_mcontext.gregs[REG_RIP];
}
__attribute__((noinline, noipa)) double hot_loop(long k) { double a = 0; for (long i = 0; i < k; i++) { a += (double)i * 1e-9; __asm__ volatile("" : "+x"(a)); } return a; }
int main(void) {
  struct sigaction sa; memset(&sa, 0, sizeof sa);
  sa.sa_sigaction = on_prof; sa.sa_flags = SA_SIGINFO | SA_RESTART; sigaction(SIGPROF, &sa, 0);
  struct itimerval it = {{0, 1000}, {0, 1000}}; setitimer(ITIMER_PROF, &it, 0);
  double acc = 0; while (n < N) acc += hot_loop(1000000);
  struct itimerval off = {{0, 0}, {0, 0}}; setitimer(ITIMER_PROF, &off, 0);
  int named = 0, inhot = 0, nomod = 0; char last[128] = "";
  for (int i = 0; i < N; i++) {
    Dl_info d; if (!dladdr(pcs[i], &d) || !d.dli_fname) { nomod++; continue; }
    if (d.dli_sname) { named++; if (!strcmp(d.dli_sname, "hot_loop")) inhot++; snprintf(last, sizeof last, "%s", d.dli_sname); }
  }
  printf("%d samples: %d in hot_loop, %d named (last name: %s), %d outside any module (acc %g)\n", N, inhot, named, last, nomod, acc);
  return 0;
}
