/* SPDX-License-Identifier: BSD-2-Clause */
// ov/micro/libmb.c -- the other module for mb.c's cross-module cases
__attribute__((noinline)) int lib_leaf(int x) { __asm__ volatile(""); return x + 1; }
int (*lib_ptr(void))(int) { return lib_leaf; }
