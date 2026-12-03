// Copyright 2023 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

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

int main() {

  if (snrt_cluster_idx() > 0) return 0;

  uint32_t errors = 0;

  uint32_t core_idx = snrt_global_core_idx();

  uint16_t in_size  = SIZE * SIZE * sizeof(uint8_t);
  uint16_t out_size = SIZE * SIZE * sizeof(uint8_t);

  // Allocate space in TCDM and copy inputs to TCDM
  if (snrt_is_dm_core()) {
    local_in    = (uint8_t *) snrt_l1_alloc_cluster_local(in_size, 64);
    local_out   = (uint8_t *) snrt_l1_alloc_cluster_local(out_size, 64);
    local_gold  = (uint8_t *) snrt_l1_alloc_cluster_local(out_size, 64);
    local_out2  = (uint8_t *) snrt_l1_alloc_cluster_local(in_size/2, 64);
    local_gold2 = (uint8_t *) snrt_l1_alloc_cluster_local(in_size/2, 64);
    local_out3  = (uint8_t *) snrt_l1_alloc_cluster_local(in_size/4, 64);
    local_out3bis = (uint8_t *) snrt_l1_alloc_cluster_local(in_size/4, 64);
    local_gold3 = (uint8_t *) snrt_l1_alloc_cluster_local(in_size/4, 64);
    snrt_dma_start_1d(local_in, golden_in, in_size);
    snrt_dma_start_1d(local_gold, golden_out, in_size);
    snrt_dma_start_1d(local_gold2, golden_out2, in_size/2);
    snrt_dma_start_1d(local_gold3, golden_out3, in_size/4);
    snrt_dma_wait_all();
  }

  snrt_cluster_hw_barrier();

  if (core_idx == 0) {
    // Enable Datamover
    GW_HWPE_WRITE(GW_HWPE_CLK_EN_OFFS, GW_HWPE_CLK_EN_DATAMOVER);
    GW_HWPE_WRITE(GW_HWPE_MUX_SEL_OFFS, GW_HWPE_MUX_SEL_DATAMOVER);

    datamover_soft_clear();

    // First job: 8b transpose, 64x64 matrix
    datamover_transpose(local_in, local_out, SIZE, SIZE, DATAMOVER_TRANSP_1ELEM);

    // Second job: 16b transpose, 32x32 matrix
    datamover_transpose(local_out, local_out2, SIZE / 2, SIZE, DATAMOVER_TRANSP_2ELEM);

    // Third job: 32b transpose, 16x16 matrix
    datamover_transpose(local_out2, local_out3bis, SIZE / 4, SIZE, DATAMOVER_TRANSP_4ELEM);

    // Fourth job: no transpose, 16x16 matrix
    datamover_copy(local_out3bis, local_out3, SIZE / 4, SIZE);

  }

  snrt_cluster_hw_barrier();

  if (core_idx == 0) {

    int status;
    snrt_interrupt_enable(IRQ_M_ACC);
    while ((status = datamover_status()) != 0) snrt_wfi();
    GW_HWPE_WRITE(GW_HWPE_EVT_CLR_OFFS, 1 << core_idx);
    snrt_interrupt_disable(IRQ_M_ACC);

    // Disable Datamover
    GW_HWPE_WRITE(GW_HWPE_CLK_EN_OFFS, 0);

    // Check computation is correct
    errors  = datamover_compare_int((uint64_t*)local_out,  (uint64_t*) local_gold,  SIZE*SIZE/8);
    errors += datamover_compare_int((uint64_t*)local_out2, (uint64_t*) local_gold2, SIZE*SIZE/16);
    errors += datamover_compare_int((uint64_t*)local_out3, (uint64_t*) local_gold3, SIZE*SIZE/32);
  }

  return errors;
}
