/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
struct cls { uint16_t type; uint16_t len; uint16_t a, b; };
__attribute__((noinline)) int check(const struct cls *c) { return c->len > 100 ? -1 : 0; }
/* walk a buffer of variable-length records; switch on the 16-bit type field (as libXi's size computation does) */
__attribute__((noinline)) long walk(const struct cls *c, int n, const char *end) {
  long size = 0;
  for (int i = 0; i < n; i++) {
    if (!c->len || (size_t)(end - (const char *)c) / 4 < c->len) return -1;
    if (check(c) < 0) return -1;
    switch (c->type) {
    case 0: size += c->a * 3 + 7; break;
    case 1: size += (c->b + 7) >> 3; size ^= c->a; break;
    case 2: size += 56; size -= c->b; break;
    case 3: size += c->a * c->b + 11; break;
    case 8: case 9: size += 16 + c->a; break;
    default: break;
    }
    c = (const struct cls *)((const char *)c + c->len * 4);
  }
  return size;
}
int main(int argc, char **argv) {
  struct cls buf[16];
  for (int i = 0; i < 16; i++) { buf[i].type = (argc > 1 ? atoi(argv[1]) : i) % 10; buf[i].len = 2; buf[i].a = i; buf[i].b = 2 * i; }
  printf("%ld\n", walk(buf, 16, (const char *)(buf + 16)));
  return 0;
}
