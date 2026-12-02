// Copyright 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// The four jobs of datamover_cluster.c on cluster 0 and a 128-line copy, while the DMA core
// streams the datamover buffers into a scratch buffer and cores 1 to 7 load the datamover buffers
// and store to their own scratch words. The DMA hits the superbanks the datamover uses, so it
// waits for grants.

#include <stdint.h>

#include "snrt.h"

#include "datamover/archi_datamover.h"
#include "datamover/datamover_utils.h"
#include "datamover/hal_datamover.h"

#include "data/datamover_data.h"

uint8_t *local_in;
uint8_t *local_out;
uint8_t *local_out2;
uint8_t *local_out3bis;
uint8_t *local_out3;
uint8_t *local_gold;
uint8_t *local_gold2;
uint8_t *local_gold3;
uint8_t *local_copy;
uint8_t *dma_dst;
uint32_t dm_bytes;
volatile uint32_t *hammer;
volatile uint32_t *stop;

static void datamover_job(uint8_t *in, uint8_t *out, uint32_t len, uint32_t mode) {
  while (datamover_acquire_job() < 0);
  datamover_in_set((unsigned int)in);
  datamover_out_set((unsigned int)out);
  datamover_len0_set(((len & 0xfff) << 12) | (len & 0xfff));
  datamover_len1_set(len & 0xfff);
  datamover_in_d0_stride_set(64);
  datamover_out_d0_stride_set(64);
  datamover_transp_mode_set(mode);
  datamover_trigger_job();
}

int main() {
  if (snrt_cluster_idx() > 0) return 0;

  uint32_t core_idx = snrt_cluster_core_idx();
  uint32_t size = SIZE * SIZE;

  if (snrt_is_dm_core()) {
    local_in      = (uint8_t *)snrt_l1_alloc_cluster_local(size, 64);
    local_out     = (uint8_t *)snrt_l1_alloc_cluster_local(size, 64);
    local_gold    = (uint8_t *)snrt_l1_alloc_cluster_local(size, 64);
    local_out2    = (uint8_t *)snrt_l1_alloc_cluster_local(size / 2, 64);
    local_gold2   = (uint8_t *)snrt_l1_alloc_cluster_local(size / 2, 64);
    local_out3    = (uint8_t *)snrt_l1_alloc_cluster_local(size / 4, 64);
    local_out3bis = (uint8_t *)snrt_l1_alloc_cluster_local(size / 4, 64);
    local_gold3   = (uint8_t *)snrt_l1_alloc_cluster_local(size / 4, 64);
    dm_bytes      = (uint32_t)(local_gold3 + size / 4 - local_in);
    local_copy    = (uint8_t *)snrt_l1_alloc_cluster_local(2 * size, 64);
    dma_dst       = (uint8_t *)snrt_l1_alloc_cluster_local(dm_bytes, 64);
    hammer = (volatile uint32_t *)snrt_l1_alloc_cluster_local(7 * 4, 64);
    stop   = (volatile uint32_t *)snrt_l1_alloc_cluster_local(4, 4);
    *stop  = 0;
    snrt_dma_start_1d(local_in, golden_in, size);
    snrt_dma_start_1d(local_gold, golden_out, size);
    snrt_dma_start_1d(local_gold2, golden_out2, size / 2);
    snrt_dma_start_1d(local_gold3, golden_out3, size / 4);
    snrt_dma_wait_all();
  }

  snrt_cluster_hw_barrier();

  if (snrt_is_dm_core()) {
    // Full sweeps, then one 64 B column per superbank (stride 256 B), so DMA beats keep hitting
    // one superbank. A DMA beat wins the superbank over the datamover's ext port. The DMA queue
    // throttles the loop, so transfers run back to back.
    uint32_t rows = dm_bytes / 256;
    while (!*stop) {
      snrt_dma_start_1d(dma_dst, local_in, dm_bytes);
      for (uint32_t sb = 0; sb < 4; sb++) {
        snrt_dma_start_2d(dma_dst + sb * 64, local_in + sb * 64, 64, 256, 256, rows);
      }
    }
    snrt_dma_wait_all();
  } else if (core_idx == 0) {
    datamover_cg_enable();
    datamover_mux_enable();
    datamover_soft_clear();

    datamover_job(local_in, local_out, 64, DATAMOVER_TRANSP_8B);
    datamover_job(local_out, local_out2, 32, DATAMOVER_TRANSP_16B);
    datamover_job(local_out2, local_out3bis, 16, DATAMOVER_TRANSP_32B);
    datamover_job(local_out3bis, local_out3, 16, DATAMOVER_TRANSP_NONE);
    // Loads and stores overlap in a long copy. Source: local_in and local_out, which follow it.
    datamover_job(local_in, local_copy, 128, DATAMOVER_TRANSP_NONE);

    snrt_interrupt_enable(IRQ_M_ACC);
    while (datamover_get_status() != 0) snrt_wfi();
    datamover_evt_clear(1 << core_idx);
    snrt_interrupt_disable(IRQ_M_ACC);
    datamover_cg_disable();
    *stop = 1;
  } else {
    // Read only: the datamover writes these buffers.
    const volatile uint32_t *src = (const volatile uint32_t *)local_in;
    volatile uint32_t *dst = hammer + core_idx - 1;
    uint32_t words = dm_bytes / 4;
    uint32_t i = (core_idx - 1) * 64;
    while (!*stop) {
      *dst = src[i];
      i = (i + 1 < words) ? i + 1 : 0;
    }
  }

  snrt_cluster_hw_barrier();

  if (core_idx != 0) return 0;

  uint32_t errors = datamover_compare_int((uint64_t *)local_out, (uint64_t *)local_gold, size / 8);
  errors += datamover_compare_int((uint64_t *)local_out2, (uint64_t *)local_gold2, size / 16);
  errors += datamover_compare_int((uint64_t *)local_out3, (uint64_t *)local_gold3, size / 32);
  errors += datamover_compare_int((uint64_t *)local_copy, (uint64_t *)local_in, size / 4);
  return errors;
}
