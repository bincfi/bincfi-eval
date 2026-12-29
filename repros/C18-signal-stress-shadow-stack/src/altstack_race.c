/* SPDX-License-Identifier: BSD-2-Clause */
/* C18 (controlled): a legal program whose signal handlers run on a sigaltstack (SA_ONSTACK), as
 * CPython's do once faulthandler is enabled, and as Go, Rust and JVM runtimes, and many C/C++
 * servers set up for crash reporting.
 * argv[1] = "above" | "below": place the alternate stack so that the low 32 bits of its
 * addresses are greater / smaller (as a signed 32-bit difference) than those of the thread
 * stack. A real process gets either at random (ASLR).  argv[2] = seconds to run.
 * The main thread keeps making short calls; SIGALRM arrives every ~10 us. */
#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
static volatile sig_atomic_t hits;
__attribute__((noinline)) static void h2(void) { hits++; asm volatile("" ::: "memory"); }
__attribute__((noinline)) static void h1(void) { h2(); asm volatile("" ::: "memory"); }
static void on_alrm(int s) { (void)s; h1(); }
__attribute__((noinline)) static long f3(long x) { asm volatile("" ::: "memory"); return x + 1; }
__attribute__((noinline)) static long f2(long x) { return f3(x) * 3; }
__attribute__((noinline)) static long f1(long x) { return f2(x) - 1; }
int main(int argc, char **argv) {
  int above = argc > 1 && !strcmp(argv[1], "above");
  int secs = argc > 2 ? atoi(argv[2]) : 10;
  uintptr_t sp = (uintptr_t)__builtin_frame_address(0);
  /* binCFI orders ring slots by `sub; jg` on their low 32 bits: a signed int32 comparison.
     The extremes of int32 make the relation certain whatever ASLR gave the thread stack. */
  uint32_t lo = above ? 0x7f000000u : 0x80010000u;
  if ((int32_t)(uint32_t)sp >= (int32_t)0x7e000000 || (int32_t)(uint32_t)sp <= (int32_t)0x81000000) {
    printf("thread stack low32 %#x too close to an int32 extreme; rerun\n", (unsigned)sp); return 3; }
  uintptr_t want = ((uintptr_t)0x3f00 << 32) | (lo & ~0xffffu);
  size_t sz = 1 << 16;
  void *alt = mmap((void *)want, sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
  if (alt == MAP_FAILED) { perror("mmap"); return 2; }
  stack_t ss = {.ss_sp = alt, .ss_size = sz};
  sigaltstack(&ss, 0);
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_alrm;
  sa.sa_flags = SA_ONSTACK | SA_RESTART;
  sigaction(SIGALRM, &sa, 0);
  struct itimerval it = {{0, 10}, {0, 10}};
  setitimer(ITIMER_REAL, &it, 0);
  printf("thread stack ~%#lx (low32 %#x), altstack %p (low32 %#x): altstack is %s\n", (unsigned long)sp,
         (unsigned)sp, alt, (unsigned)(uintptr_t)alt, above ? "ABOVE" : "BELOW");
  fflush(stdout);
  time_t end = time(0) + secs;
  long acc = 0, n = 0;
  while (time(0) < end)
    for (int i = 0; i < 100000; i++, n++) acc += f1(i);
  struct itimerval off = {{0, 0}, {0, 0}};
  setitimer(ITIMER_REAL, &off, 0);
  printf("ok: %ld calls, %d signals (acc %ld)\n", n, (int)hits, acc);
  return 0;
}
