// Copyright 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// The four jobs of datamover_cluster.c on cluster 0 and a 128-line copy, while the DMA core
// streams the datamover buffers into a scratch buffer. The DMA hits the superbanks the datamover
// uses, so the datamover waits for grants.

#include <stdint.h>

#include "snrt.h"
#include "gw_hwpe_subsystem_addrmap.h"

#define GW_HWPE_BASE        GW_HWPE_BASE_ADDR(snrt_cluster())
#define DATAMOVER_BASE_ADDR (GW_HWPE_BASE + GW_HWPE_DATAMOVER_OFFS)

#include "datamover/datamover_utils.h"
#include "datamover_hal.h"

#include "data/datamover_data.h"

#define GW_HWPE_WRITE(offs, value) \
  (*(volatile uint32_t *)(GW_HWPE_BASE + (offs)) = (uint32_t)(value))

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
volatile uint32_t *stop;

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
    stop          = (volatile uint32_t *)snrt_l1_alloc_cluster_local(4, 4);
    *stop         = 0;
    snrt_dma_start_1d(local_in, golden_in, size);
    snrt_dma_start_1d(local_gold, golden_out, size);
    snrt_dma_start_1d(local_gold2, golden_out2, size / 2);
    snrt_dma_start_1d(local_gold3, golden_out3, size / 4);
    snrt_dma_wait_all();
  }

  snrt_cluster_hw_barrier();

  if (snrt_is_dm_core()) {
    // Full sweeps, then one 64 B column per superbank (stride 256 B), so DMA beats keep hitting
    // one superbank. The DMA queue throttles the loop, so transfers run back to back.
    uint32_t rows = dm_bytes / 256;
    while (!*stop) {
      snrt_dma_start_1d(dma_dst, local_in, dm_bytes);
      for (uint32_t sb = 0; sb < 4; sb++) {
        snrt_dma_start_2d(dma_dst + sb * 64, local_in + sb * 64, 64, 256, 256, rows);
      }
    }
    snrt_dma_wait_all();
  } else if (core_idx == 0) {
    GW_HWPE_WRITE(GW_HWPE_CLK_EN_OFFS, GW_HWPE_CLK_EN_DATAMOVER);
    GW_HWPE_WRITE(GW_HWPE_MUX_SEL_OFFS, GW_HWPE_MUX_SEL_DATAMOVER);
    datamover_soft_clear();

    datamover_transpose(local_in, local_out, SIZE, SIZE, DATAMOVER_TRANSP_1ELEM);
    datamover_transpose(local_out, local_out2, SIZE / 2, SIZE, DATAMOVER_TRANSP_2ELEM);
    datamover_transpose(local_out2, local_out3bis, SIZE / 4, SIZE, DATAMOVER_TRANSP_4ELEM);
    datamover_copy(local_out3bis, local_out3, SIZE / 4, SIZE);
    // Loads and stores overlap in a long copy. Source: local_in and local_out, which follow it.
    datamover_copy(local_in, local_copy, 2 * SIZE, SIZE);

    snrt_interrupt_enable(IRQ_M_ACC);
    while (datamover_status() != 0) snrt_wfi();
    GW_HWPE_WRITE(GW_HWPE_EVT_CLR_OFFS, 1 << core_idx);
    snrt_interrupt_disable(IRQ_M_ACC);
    GW_HWPE_WRITE(GW_HWPE_CLK_EN_OFFS, 0);
    *stop = 1;
  }

  snrt_cluster_hw_barrier();

  if (core_idx != 0) return 0;

  uint32_t errors = datamover_compare_int((uint64_t *)local_out, (uint64_t *)local_gold, size / 8);
  errors += datamover_compare_int((uint64_t *)local_out2, (uint64_t *)local_gold2, size / 16);
  errors += datamover_compare_int((uint64_t *)local_out3, (uint64_t *)local_gold3, size / 32);
  errors += datamover_compare_int((uint64_t *)local_copy, (uint64_t *)local_in, size / 4);
  return errors;
}
