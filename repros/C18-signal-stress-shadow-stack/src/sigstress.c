/* SPDX-License-Identifier: BSD-2-Clause */
/* C18: legal program, many asynchronous signals.  The main loop keeps calling short functions
 * (and the vDSO's clock_gettime) while SIGALRM arrives at random points; SIGPROF comes from
 * kill(self).  argv[1]: 0 = handlers on the thread's stack, 1 = SA_ONSTACK on a sigaltstack
 * (CPython installs every handler with SA_ONSTACK; faulthandler gives the thread an altstack).
 * argv[2]: rounds.  argv[3]: 1 = also call clock_gettime (vDSO) in the loop. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
static volatile sig_atomic_t n_alrm, n_prof;
static void on_prof(int s) { (void)s; n_prof++; }
static void on_alrm(int s) { (void)s; n_alrm++; }
__attribute__((noinline)) static double leaf(long x) { return (double)x / 1e9; }
__attribute__((noinline)) static double mid(long x, int vdso) {
  struct timespec ts = {0, 0};
  if (vdso) clock_gettime(CLOCK_MONOTONIC, &ts);
  return leaf(ts.tv_nsec + x);
}
int main(int argc, char **argv) {
  int onstack = argc > 1 && atoi(argv[1]);
  long rounds = argc > 2 ? atol(argv[2]) : 100000;
  int vdso = argc > 3 ? atoi(argv[3]) : 1;
  if (onstack) {
    stack_t ss = {.ss_sp = malloc(1 << 16), .ss_size = 1 << 16};
    sigaltstack(&ss, 0);
  }
  struct sigaction sa = {0};
  sa.sa_flags = onstack ? SA_ONSTACK : 0;
  sa.sa_handler = on_prof; sigaction(SIGPROF, &sa, 0);
  sa.sa_handler = on_alrm; sigaction(SIGALRM, &sa, 0);
  double acc = 0;
  for (long i = 0; i < rounds; i++) {
    kill(getpid(), SIGPROF);
    long want = n_alrm + 1;
    struct itimerval it = {{0, 0}, {0, 1 + rand() % 10}};
    setitimer(ITIMER_REAL, &it, 0);
    while (n_alrm < want) acc += mid(i, vdso);
  }
  printf("ok rounds=%ld prof=%d alrm=%d (acc %g)\n", rounds, (int)n_prof, (int)n_alrm, acc);
  return 0;
}
