/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdio.h>
#include <stdlib.h>
typedef long (*fn)(long);
__attribute__((noinline)) long f0(long x) { return x + 1; }
__attribute__((noinline)) long f1(long x) { return x ^ 3; }
__attribute__((noinline)) long f2(long x) { return x * 3; }
__attribute__((noinline)) long f3(long x) { return x - 7; }
fn tab[4] = {f0, f1, f2, f3};
int main(int c, char **v) {
  long n = atol(v[1]), s = 0; unsigned m = c > 2 ? 3 : 0;   /* 1 target, or 4 in turn */
  for (long i = 0; i < n; i++) s = tab[i & m](s);
  printf("%ld\n", s); return 0;
}
