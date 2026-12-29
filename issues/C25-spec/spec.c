/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <x86intrin.h>
#define ROUNDS 32
extern void site_mem(void), site_jmp(void), site_hist(void), site_plain(void), site_rp(void), site_tp(void), site_icall(void), gadget_A(void), benign_B(void);
extern unsigned char probe[];
extern void *fp;
static inline uint64_t reload(volatile unsigned char *p) {
  unsigned a; _mm_lfence(); uint64_t t0 = __rdtscp(&a); _mm_lfence(); (void)*p; uint64_t t1 = __rdtscp(&a); _mm_lfence(); return t1 - t0;
}
static int cmp(const void *a, const void *b) { uint64_t x = *(uint64_t *)a, y = *(uint64_t *)b; return x < y ? -1 : x > y; }
int main(int argc, char **argv) {
  int trials = argc > 2 ? atoi(argv[2]) : 2000;
  /* calibrate: cached vs flushed probe */
  uint64_t hit[501], miss[501];
  for (int i = 0; i < 501; i++) { (void)*(volatile unsigned char *)probe; hit[i] = reload(probe); _mm_clflush(probe); _mm_mfence(); miss[i] = reload(probe); }
  qsort(hit, 501, 8, cmp); qsort(miss, 501, 8, cmp);
  uint64_t th = (hit[250] + miss[250]) / 2;
  printf("calibration: cached %lu, flushed %lu cycles (median); threshold %lu\n", hit[250], miss[250], th);
  struct { const char *n; void (*s)(void); } v[] = {{"plain call *%r11", site_plain}, {"retpoline (original)", site_rp},
      {"T' (planned thunk)", site_tp}, {"icall protocol (jmp *)", site_icall}, {"plain call *fp(%rip)", site_mem}, {"plain jmp *%r11", site_jmp}, {"plain call *%r11 after lookup", site_hist}, {"control: B only, no training", 0}};
  const char *only = argc > 1 ? argv[1] : "all";
  for (unsigned k = 0; k < sizeof v / sizeof *v; k++) {
    if (strcmp(only, "all") && !strstr(v[k].n, only)) continue;
    int hits = 0;
    for (int t = 0; t < trials; t++) {
      void (*s)(void) = v[k].s ? v[k].s : site_plain;
      uintptr_t a = v[k].s ? (uintptr_t)gadget_A : (uintptr_t)benign_B, b = (uintptr_t)benign_B;
      /* the same path every iteration: only the last call goes to B (selected without a branch) */
      for (int i = 0; i <= ROUNDS; i++) {
        uintptr_t last = -(uintptr_t)(i == ROUNDS);
        fp = (void *)((a & ~last) | (b & last));
        _mm_clflush(probe); _mm_clflush(&fp); _mm_mfence();
        s();
      }
      if (reload(probe) < th) hits++;
    }
    printf("%-30s probe cached after the call to B: %5d / %d (%.1f%%)\n", v[k].n, hits, trials, 100.0 * hits / trials);
  }
  return 0;
}
