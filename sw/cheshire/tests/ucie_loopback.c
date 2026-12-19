// Copyright 2023 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Author: Chen Wu <chenwu@iis.ee.ethz.ch>

#define UCIE_PCS_SKIP_TRACK
#define UCIE_PCS_LOOPBACK2

#include <stdint.h>
#include "params.h"
#include "util.h"
#include "gw_addrmap_64b.h"
#include "gw_raw_addrmap_64b.h"
#include "gw_host.h"

#define TRANSFER_DATA 0xdeadbeef
#define UCIE_LB2_OFFSET 0x80000u


int main() {

  // Enable clk/rst for ucie tiles
  volatile gw_ucie_tile_regs_t *ucie_cfg0 = (volatile gw_ucie_tile_regs_t *)(uintptr_t)&gwaihir_addrmap_64b.ucie0_tile_cfg;
  volatile gw_ucie_tile_regs_t *ucie_cfg1 = (volatile gw_ucie_tile_regs_t *)(uintptr_t)&gwaihir_addrmap_64b.ucie1_tile_cfg;

  if (!ucie_tiles_enable(ucie_cfg0, ucie_cfg1,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie0_axi_serial_cfg.ctrl,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie1_axi_serial_cfg.ctrl,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie0_ucie_cfg,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie1_ucie_cfg))
    return 1;

#ifdef GW_UCIE_CLOSED_PCS
  volatile uint32_t *alias_wr = (volatile uint32_t *)((uintptr_t)&gwaihir_addrmap_64b.ucie0.l2_spm_0 + UCIE_LB2_OFFSET);
  volatile uint32_t *local_rd = (volatile uint32_t *)((uintptr_t)&gwaihir_addrmap_64b.l2_spm_0 + UCIE_LB2_OFFSET);
#else
  // Write to chiplet1's L2 through the ucie0 alias window (routed via UCIe).
  volatile uint32_t *alias_wr = (volatile uint32_t *)&gwaihir_addrmap_64b.ucie0.l2_spm_0;
  // Read back through the canonical address (routed via the local NoC).
  volatile uint32_t *local_rd = (volatile uint32_t *)&gwaihir_addrmap_64b.l2_spm_2;
#endif

  (*alias_wr) = TRANSFER_DATA;

  fence();

  return (*local_rd != TRANSFER_DATA);

}
