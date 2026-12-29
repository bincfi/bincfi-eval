/* SPDX-License-Identifier: BSD-2-Clause */
// ov/micro/mb.c -- per-event cost of each kind of control transfer binCFI instruments.
// Each test runs N iterations of one kind of transfer and prints ns per iteration. Built with gcc -O2 (default PLT,
// Ubuntu's -fcf-protection), libmb.so next to it (rpath $ORIGIN) for the cross-module cases.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

__attribute__((noinline)) int leaf(int x) { __asm__ volatile(""); return x + 1; }
__attribute__((noinline)) int mid(int x) { return leaf(x) + 1; }          // call depth 2
extern int lib_leaf(int x);                                              // libmb.so, through the PLT
extern int (*lib_ptr(void))(int);                                       // a pointer to lib_leaf
typedef int (*fn)(int);
fn volatile ptr_leaf = leaf;

// a dense switch (jump table) and a computed-goto interpreter, both inside one function
__attribute__((noinline)) int sw(int op, int x) {
    switch (op) {
    case 0: return x + 1;  case 1: return x ^ 3;  case 2: return x * 3;  case 3: return x - 7;
    case 4: return x << 1; case 5: return x >> 1; case 6: return x | 9;  case 7: return x & 0xff;
    case 8: return x + 11; case 9: return x ^ 13; case 10: return x * 5; case 11: return x - 17;
    case 12: return x + 19; case 13: return x ^ 23; case 14: return x * 7; default: return x - 29;
    }
}
__attribute__((noinline)) long interp(const unsigned char *code, long n) {
    static void *T[] = {&&op_add, &&op_xor, &&op_mul, &&op_sub, &&op_next};
    long acc = 0, i = 0, pc = 0;
#define NEXT goto *T[code[pc++]]
    NEXT;
op_add: acc += 3; NEXT;
op_xor: acc ^= 5; NEXT;
op_mul: acc *= 3; NEXT;
op_sub: acc -= 1; NEXT;
op_next: if (++i >= n) return acc; pc = 0; NEXT;
}
// a tail call through a pointer: `jmp *` at -O2
__attribute__((noinline)) int tail(fn f, int x) { return f(x + 1); }

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
#define RUN(name, n, body) do { double t0 = now(); for (long i = 0; i < (n); i++) { body; } \
    printf("%-14s %7.2f ns\n", name, (now() - t0) * 1e9 / (n)); } while (0)

int main(int argc, char **argv) {
    long N = argc > 1 ? atol(argv[1]) : 50000000;
    volatile int s = 0; int x = 0;
    fn lp = lib_ptr();
    unsigned char *rnd = malloc(1 << 16); unsigned r = 12345;
    for (int i = 0; i < 1 << 16; i++) { r = r * 1103515245 + 12345; rnd[i] = (r >> 16) & 15; }
    unsigned char prog_seq[] = {0, 1, 2, 3, 0, 1, 2, 3, 4};   // 9 dispatches per pass, a fixed sequence
    unsigned char *prog_rnd = malloc(1025); for (int i = 0; i < 1024; i++) prog_rnd[i] = rnd[i] & 3; prog_rnd[1024] = 4;
    static char str[16] = "hello, world"; char *volatile sp = str;

    RUN("empty-loop", N, s += i);
    RUN("call-direct", N, x = leaf(x));
    RUN("call-depth2", N, x = mid(x));
    RUN("call-indirect", N, x = ptr_leaf(x));
    RUN("call-plt", N, x = lib_leaf(x));
    RUN("call-xmod-ptr", N, x = lp(x));
    RUN("libc-strlen", N, x += strlen(sp));
    RUN("switch-seq", N, x = sw(i & 15, x));
    RUN("switch-rnd", N, x = sw(rnd[i & 0xffff], x));
    RUN("tailcall-ptr", N, x = tail(leaf, x));
    { double t0 = now(); long n = N / 9; long a = interp(prog_seq, n);
      printf("%-14s %7.2f ns\n", "goto-seq", (now() - t0) * 1e9 / (n * 9)); s += a; }
    { double t0 = now(); long n = N / 1025; long a = interp(prog_rnd, n);
      printf("%-14s %7.2f ns\n", "goto-rnd", (now() - t0) * 1e9 / (n * 1025)); s += a; }
    return (s + x) == 42;
}
