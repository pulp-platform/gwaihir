// Copyright 2026 ETH Zurich and University of Bologna.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

// Author: Lorenzo Leone <lleone@iis.ee.ethz.ch>

// UCIe serial-link raw-mode loopback: send one plain 256-bit payload from
// UCIe0's raw-mode TX path to UCIe1's raw-mode RX path (an AW-mode raw write
// on one side, a raw read on the other) and verify it arrives unchanged.
// This is exactly the sequence that will bring the physical link up once the
// two UCIe tiles sit on separate dies: raw mode is a link bring-up/
// calibration mechanism, decoupled from and independent of AXI, used to
// prove the serial link itself works before trusting AXI traffic over it.

#define UCIE_PCS_SKIP_TRACK
#define UCIE_PCS_LOOPBACK2

#include <stdint.h>

#include "params.h"
#include "util.h"
#include "gw_addrmap_64b.h"
#include "gw_raw_addrmap_64b.h"
#include "gw_host.h"

#define RAW_WORDS_PER_SAMPLE 8
#define POLL_TIMEOUT 100000

// Nontrivial pattern with one distinctive word, so a truncated/misaligned
// readback can't accidentally look like a match.
#define PATTERN_SEED 0xdead0000u
#define PATTERN_MARKER_IDX 4u
#define PATTERN_MARKER 0xdeadbeefu

typedef volatile slink_reg_NumLanes_100_EnDdr_0_NumBits_100_RawModeNumWords_8_t slink_regs_t;

static void slink_raw_configure_tx(slink_regs_t *regs) {
  regs->raw_mode_en.w = 1;
  regs->raw_mode_in_ch_sel.w = 0;
  regs->raw_mode_out_ch_mask[0].w = 1;
  // Clear TX FIFO before transmitting
  regs->raw_mode_out_data_fifo_ctrl.w = 1;
}

static void slink_raw_configure_rx(slink_regs_t *regs) {
  regs->raw_mode_en.w = 1;
  regs->raw_mode_in_ch_sel.w = 0;
}

static void slink_raw_disable(slink_regs_t *regs) {
  regs->raw_mode_out_en.w = 0;
  regs->raw_mode_en.w = 0;
}

static int slink_raw_wait_rx_valid(slink_regs_t *regs) {
  for (uint32_t timeout = 0; timeout < POLL_TIMEOUT; timeout++) {
    if (regs->raw_mode_in_data_valid[0].f.raw_mode_in_data_valid) {
      return 0;
    }
  }
  return 1;
}

int main() {
  uint32_t tx_sample[RAW_WORDS_PER_SAMPLE];
  uint32_t rx_sample[RAW_WORDS_PER_SAMPLE];

  slink_regs_t *ucie0_slink = &gwaihir_addrmap_64b.ucie0_axi_serial_cfg;
  slink_regs_t *ucie1_slink = &gwaihir_addrmap_64b.ucie1_axi_serial_cfg;
#ifdef GW_UCIE_CLOSED_PCS
  slink_regs_t *rx_slink = ucie0_slink;
#else
  slink_regs_t *rx_slink = ucie1_slink;
#endif

  // Enable clk/rst for ucie tiles
  volatile gw_ucie_tile_regs_t *ucie_cfg0 = (volatile gw_ucie_tile_regs_t *)(uintptr_t)&gwaihir_addrmap_64b.ucie0_tile_cfg;
  volatile gw_ucie_tile_regs_t *ucie_cfg1 = (volatile gw_ucie_tile_regs_t *)(uintptr_t)&gwaihir_addrmap_64b.ucie1_tile_cfg;

  if (!ucie_tiles_enable(ucie_cfg0, ucie_cfg1,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie0_axi_serial_cfg.ctrl,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie1_axi_serial_cfg.ctrl,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie0_ucie_cfg,
                         (uintptr_t)&gwaihir_addrmap_64b.ucie1_ucie_cfg))
    return 1;

  for (uint32_t i = 0; i < RAW_WORDS_PER_SAMPLE; i++) {
    tx_sample[i] = PATTERN_SEED + i;
  }
  tx_sample[PATTERN_MARKER_IDX] = PATTERN_MARKER;

  slink_raw_configure_rx(rx_slink);
  slink_raw_configure_tx(ucie0_slink);

  for (uint32_t i = 0; i < RAW_WORDS_PER_SAMPLE; i++) {
    ucie0_slink->raw_mode_out_data_fifo[i].w = tx_sample[i];
  }
  ucie0_slink->raw_mode_push.w = 1;
  ucie0_slink->raw_mode_out_en.w = 1;
  // RX: wait for a valid read data
  if (slink_raw_wait_rx_valid(rx_slink)) {
    slink_raw_disable(ucie0_slink);
    slink_raw_disable(ucie1_slink);
    return 2;
  }

  // Pop word by word from the RAW data in register
  for (uint32_t i = 0; i < RAW_WORDS_PER_SAMPLE; i++) {
    rx_sample[i] = rx_slink->raw_mode_in_data[i].w;
  }
  rx_slink->raw_mode_pop.w = 1;

  slink_raw_disable(ucie0_slink);
  slink_raw_disable(ucie1_slink);

  for (uint32_t i = 0; i < RAW_WORDS_PER_SAMPLE; i++) {
    if (rx_sample[i] != tx_sample[i]) {
      return 3;
    }
  }

  return 0;
}
