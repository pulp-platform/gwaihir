// Copyright 2023 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Francesco Conti <f.conti@unibo.it>
//

#pragma once

#define ERR 0x0011

static inline int datamover_compare_int(
  uint64_t *actual,
  uint64_t *golden,
  int len
) {
  // Volatile 32-bit loads: a 64-bit compare of two loads becomes vcpop.m, which Spatz does not
  // implement.
  const volatile uint32_t *a = (const volatile uint32_t *)actual;
  const volatile uint32_t *g = (const volatile uint32_t *)golden;
  int errors = 0;
  for (int i=0; i<len; i++) {
    errors += (a[2*i] != g[2*i]) | (a[2*i+1] != g[2*i+1]);
#ifdef VERBOSE
    if ((a[2*i] != g[2*i]) | (a[2*i+1] != g[2*i+1])) {
      printf("  0x%08x%08x <- 0x%08x%08x @ 0x%08x (%d)\n", g[2*i+1], g[2*i], a[2*i+1], a[2*i],
             (actual+i), i);
    }
#endif
  }
  return errors;
}
