/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdio.h>
#include <stdlib.h>
/* an indirect call (a function pointer chosen at run time): with retpolines it goes through a thunk that
   replaces its own return address with the target and returns to it */
__attribute__((noinline)) static int twice(int x) { return 2 * x; }
__attribute__((noinline)) static int square(int x) { return x * x; }
int main(int argc, char **argv) {
  int (*f)(int) = argc > 1 ? square : twice;
  printf("%d\n", f(argc > 1 ? atoi(argv[1]) : 21));
  return 0;
}
