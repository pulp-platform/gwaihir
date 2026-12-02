// Copyright 2025 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Tim Fischer <fischeti@iis.ee.ethz.ch>

`include "axi/assign.svh"

module gwaihir_top
  import gwaihir_pkg::*;
  import cheshire_pkg::*;
  import floo_pkg::*;
  import snitch_cluster_wrapper_pkg::*;
  import floo_gwaihir_noc_pkg::*;
  import ucie_slink_reg_pkg::*;
(
  input logic       clk_i,
  input logic       rst_ni,
  input logic       test_mode_i,
  input logic [1:0] boot_mode_i,
  input logic       rtc_i,
  input logic       clk_rst_bypass_i,

  // JTAG
  input  logic jtag_tck_i,
  input  logic jtag_trst_ni,
  input  logic jtag_tms_i,
  input  logic jtag_tdi_i,
  output logic jtag_tdo_o,
  output logic jtag_tdo_oe_o,

  // UART interface
  output logic uart_tx_o,
  input  logic uart_rx_i,

  // UART modem flow control
  output logic uart_rts_no,
  output logic uart_dtr_no,
  input  logic uart_cts_ni,
  input  logic uart_dsr_ni,
  input  logic uart_dcd_ni,
  input  logic uart_rin_ni,

  // I2C interface
  output logic i2c_sda_o,
  input  logic i2c_sda_i,
  output logic i2c_sda_en_o,
  output logic i2c_scl_o,
  input  logic i2c_scl_i,
  output logic i2c_scl_en_o,

  // SPI host interface
  output logic                 spih_sck_o,
  output logic                 spih_sck_en_o,
  output logic [SpihNumCs-1:0] spih_csb_o,
  output logic [SpihNumCs-1:0] spih_csb_en_o,
  output logic [          3:0] spih_sd_o,
  output logic [          3:0] spih_sd_en_o,
  input  logic [          3:0] spih_sd_i,

  // GPIO interface
  input  logic [31:0] gpio_i,
  output logic [31:0] gpio_o,
  output logic [31:0] gpio_en_o,

  // APB configuration interfaces
  output csh_apb_req_t  [CshRegExtNumSlv-1:0] apb_req_o,
  input  csh_apb_resp_t [CshRegExtNumSlv-1:0] apb_rsp_i,

  // Serial link interface
  input  logic [SlinkNumChan-1:0]                    slink_rcv_clk_i,
  output logic [SlinkNumChan-1:0]                    slink_rcv_clk_o,
  input  logic [SlinkNumChan-1:0][SlinkNumLanes-1:0] slink_i,
  output logic [SlinkNumChan-1:0][SlinkNumLanes-1:0] slink_o,

  // PCIe interface
  inout  wire        pcie_refclk_n,
  inout  wire        pcie_refclk_p,
  input  logic       pcie_button_rst_ni,
  inout  wire  [1:0] pcie_rx_p,
  inout  wire  [1:0] pcie_rx_n,
  inout  wire  [1:0] pcie_tx_p,
  inout  wire  [1:0] pcie_tx_n,
  input  logic       pcie_test_clk_en_i,
  input  logic       pcie_test_coreclk_i,
  input  logic       pcie_test_rst_en_i,
  input  logic       pcie_test_rst_n_i,
  input  logic       pcie_test_phy_rst_n_i,
  input  logic       pcie_jtag_phys_tdi_i,
  input  logic       pcie_jtag_phys_tck_i,
  input  logic       pcie_jtag_phys_tms_i,
  input  logic       pcie_jtag_phys_trst_ni,
  output logic       pcie_jtag_phys_tdo_o,

  // UCIe interface (one module per UCIe tile)
  input  logic [NumUcieTiles-1:0]      ucie_refclk_i,
  output logic [NumUcieTiles-1:0]      ucie_txckp_o,
  output logic [NumUcieTiles-1:0]      ucie_txckn_o,
  output logic [NumUcieTiles-1:0][7:0] ucie_txdata_o,
  output logic [NumUcieTiles-1:0]      ucie_txtrk_o,
  output logic [NumUcieTiles-1:0]      ucie_txvld_o,
  input  logic [NumUcieTiles-1:0]      ucie_rxckp_i,
  input  logic [NumUcieTiles-1:0]      ucie_rxckn_i,
  input  logic [NumUcieTiles-1:0][7:0] ucie_rxdata_i,
  input  logic [NumUcieTiles-1:0]      ucie_rxtrk_i,
  input  logic [NumUcieTiles-1:0]      ucie_rxvld_i,
  output logic [NumUcieTiles-1:0]      ucie_txclksb_o,
  output logic [NumUcieTiles-1:0]      ucie_txdatasb_o,
  input  logic [NumUcieTiles-1:0]      ucie_rxclksb_i,
  input  logic [NumUcieTiles-1:0]      ucie_rxdatasb_i,

  // AXI ports to DRAM
  output csh_axi_llc_req_t axi_llc_mst_req_o,
  input  csh_axi_llc_rsp_t axi_llc_mst_rsp_i,

  // FlooNoC ports for feed-through to the memory controller
  output floo_req_t  cheshire_external_floo_req_south_o,
  input  floo_rsp_t  cheshire_external_floo_rsp_south_i,
  output floo_wide_t cheshire_external_floo_wide_south_o,
  input  floo_req_t  cheshire_external_floo_req_south_i,
  output floo_rsp_t  cheshire_external_floo_rsp_south_o,
  input  floo_wide_t cheshire_external_floo_wide_south_i,

  input  floo_req_t  memctrl_external_floo_req_south_i,
  output floo_rsp_t  memctrl_external_floo_rsp_south_o,
  input  floo_wide_t memctrl_external_floo_wide_south_i,
  output floo_req_t  memctrl_external_floo_req_south_o,
  input  floo_rsp_t  memctrl_external_floo_rsp_south_i,
  output floo_wide_t memctrl_external_floo_wide_south_o,
  // FlooNoC ports for dummy tiles in memory controller
  output floo_req_t  cheshire_external_floo_req_west_o,
  input  floo_rsp_t  cheshire_external_floo_rsp_west_i,
  output floo_wide_t cheshire_external_floo_wide_west_o,
  input  floo_req_t  cheshire_external_floo_req_west_i,
  output floo_rsp_t  cheshire_external_floo_rsp_west_o,
  input  floo_wide_t cheshire_external_floo_wide_west_i,

  output floo_req_t  tum_external_floo_req_east_o,
  input  floo_rsp_t  tum_external_floo_rsp_east_i,
  output floo_wide_t tum_external_floo_wide_east_o,
  input  floo_req_t  tum_external_floo_req_east_i,
  output floo_rsp_t  tum_external_floo_rsp_east_o,
  input  floo_wide_t tum_external_floo_wide_east_i,

  output id_t        ext_dummy_x2y4_id_o,
  output floo_req_t  ext_dummy_x2y4_floo_req_o,
  input  floo_rsp_t  ext_dummy_x2y4_floo_rsp_i,
  output floo_wide_t ext_dummy_x2y4_floo_wide_o,
  input  floo_req_t  ext_dummy_x2y4_floo_req_i,
  output floo_rsp_t  ext_dummy_x2y4_floo_rsp_o,
  input  floo_wide_t ext_dummy_x2y4_floo_wide_i,

  output id_t        ext_dummy_x3y4_id_o,
  output floo_req_t  ext_dummy_x3y4_floo_req_o,
  input  floo_rsp_t  ext_dummy_x3y4_floo_rsp_i,
  output floo_wide_t ext_dummy_x3y4_floo_wide_o,
  input  floo_req_t  ext_dummy_x3y4_floo_req_i,
  output floo_rsp_t  ext_dummy_x3y4_floo_rsp_o,
  input  floo_wide_t ext_dummy_x3y4_floo_wide_i
);

  floo_req_t [MeshDim.x-1:0][MeshDim.y-1:0][West:North] floo_req_in, floo_req_out;
  floo_rsp_t [MeshDim.x-1:0][MeshDim.y-1:0][West:North] floo_rsp_in, floo_rsp_out;
  floo_wide_t [MeshDim.x-1:0][MeshDim.y-1:0][West:North] floo_wide_in, floo_wide_out;

  ///////////////////
  // Cluster tiles //
  ///////////////////

  logic [NumClusters-1:0][NrCores-1:0] debug_req, meip, mtip, msip;

  // TODO: Connect the debug and interrupt signals
  assign debug_req = '0;
  assign meip      = '0;
  assign mtip      = '0;
  assign msip      = '0;

  for (genvar c = 0; c < NumClusters; c++) begin : gen_clusters

    localparam int ClusterSamIdx = 2 * c + ClusterX0Y0SamIdx;
    localparam id_t ClusterId = CollectiveSam[ClusterSamIdx].idx.id;
    localparam id_t ClusterPhysicalId = gwaihir_pkg::SamPhysical[ClusterSamIdx].idx;
    localparam int X = int'(ClusterPhysicalId.x);
    localparam int Y = int'(ClusterPhysicalId.y);
    localparam int unsigned HartBaseId = c * NrCores + 1;  // Cheshire is hart 0
    localparam axi_wide_in_addr_t ClusterBaseAddr = Sam[ClusterSamIdx].start_addr;
    localparam axi_wide_in_addr_t ClusterBaseOffset = Sam[ClusterSamIdx].end_addr - ClusterBaseAddr;

    cluster_tile i_cluster_tile (
      .clk_i,
      .rst_ni,
      .test_enable_i        (test_mode_i),
      .clk_rst_bypass_i     (clk_rst_bypass_i),
      .debug_req_i          (debug_req[c]),
      .meip_i               (meip[c]),
      .mtip_i               (mtip[c]),
      .msip_i               (msip[c]),
      .hart_base_id_i       (HartBaseId[9:0]),
      .cluster_base_addr_i  (ClusterBaseAddr),
      .cluster_base_offset_i(ClusterBaseOffset),
      .id_i                 (ClusterId),
      .floo_req_o           (floo_req_out[X][Y]),
      .floo_rsp_i           (floo_rsp_in[X][Y]),
      .floo_wide_o          (floo_wide_out[X][Y]),
      .floo_req_i           (floo_req_in[X][Y]),
      .floo_rsp_o           (floo_rsp_out[X][Y]),
      .floo_wide_i          (floo_wide_in[X][Y])
    );
  end

  ////////////
  // H-tile //
  ////////////

  logic [htile_snitch_cluster_wrapper_pkg_htile::NrCores-1:0]
      htile_debug_req, htile_meip, htile_mtip, htile_msip;

  assign htile_debug_req = '0;
  assign htile_meip      = '0;
  assign htile_mtip      = '0;
  assign htile_msip      = '0;

  localparam id_t HtileId = CollectiveSam[HtileSamIdx].idx.id;
  localparam id_t HtilePhysicalId = SamPhysical[HtileSamIdx].idx;
  localparam int HtileX = int'(HtilePhysicalId.x);
  localparam int HtileY = int'(HtilePhysicalId.y);
  localparam int unsigned HtileHartBaseId = NumClusters * NrCores + 1;  // Cheshire is hart 0
  localparam axi_wide_in_addr_t HtileBaseAddr = Sam[HtileSamIdx].start_addr;
  localparam axi_wide_in_addr_t HtileBaseOffset = Sam[HtileSamIdx].end_addr - HtileBaseAddr;

  h_tile i_htile (
    .clk_i,
    .rst_ni,
    .test_enable_i        (test_mode_i),
    .clk_rst_bypass_i     (clk_rst_bypass_i),
    .debug_req_i          (htile_debug_req),
    .meip_i               (htile_meip),
    .mtip_i               (htile_mtip),
    .msip_i               (htile_msip),
    .hart_base_id_i       (HtileHartBaseId[9:0]),
    .cluster_base_addr_i  (HtileBaseAddr),
    .cluster_base_offset_i(HtileBaseOffset),
    .id_i                 (HtileId),
    .floo_req_west_o      (floo_req_out[HtileX][HtileY][West]),
    .floo_rsp_west_i      (floo_rsp_in[HtileX][HtileY][West]),
    .floo_wide_west_o     (floo_wide_out[HtileX][HtileY][West]),
    .floo_req_west_i      (floo_req_in[HtileX][HtileY][West]),
    .floo_rsp_west_o      (floo_rsp_out[HtileX][HtileY][West]),
    .floo_wide_west_i     (floo_wide_in[HtileX][HtileY][West]),
    .floo_req_south_o     (floo_req_out[HtileX][HtileY][South]),
    .floo_rsp_south_i     (floo_rsp_in[HtileX][HtileY][South]),
    .floo_wide_south_o    (floo_wide_out[HtileX][HtileY][South]),
    .floo_req_south_i     (floo_req_in[HtileX][HtileY][South]),
    .floo_rsp_south_o     (floo_rsp_out[HtileX][HtileY][South]),
    .floo_wide_south_i    (floo_wide_in[HtileX][HtileY][South])
  );
  assign floo_req_out[HtileX][HtileY][North]  = '0;
  assign floo_rsp_out[HtileX][HtileY][North]  = '0;
  assign floo_wide_out[HtileX][HtileY][North] = '0;
  assign floo_req_out[HtileX][HtileY][East]   = '0;
  assign floo_rsp_out[HtileX][HtileY][East]   = '0;
  assign floo_wide_out[HtileX][HtileY][East]  = '0;

  ///////////////////
  // Cheshire tile //
  ///////////////////

  // TODO(fischeti): Connect the interrupt signals
  logic [iomsb(int'(NumIrqCtxts*CheshireCfg.NumExtIrqHarts)):0] xeip_ext;
  logic [            iomsb(int'(CheshireCfg.NumExtIrqHarts)):0] mtip_ext;
  logic [            iomsb(int'(CheshireCfg.NumExtIrqHarts)):0] msip_ext;

  localparam id_t CheshireId = CollectiveSam[CheshireInternalSamIdx].idx.id;
  localparam id_t CheshirePhysicalId = SamPhysical[CheshireInternalSamIdx].idx;

  cheshire_tile i_cheshire_tile (
    .clk_i,
    .rst_ni,
    .test_mode_i,
    .boot_mode_i,
    .rtc_i,
    .xeip_ext_o       (xeip_ext),
    .mtip_ext_o       (mtip_ext),
    .msip_ext_o       (msip_ext),
    .jtag_tck_i,
    .jtag_trst_ni,
    .jtag_tms_i,
    .jtag_tdi_i,
    .jtag_tdo_o,
    .jtag_tdo_oe_o,
    .uart_tx_o,
    .uart_rx_i,
    .uart_rts_no,
    .uart_dtr_no,
    .uart_cts_ni,
    .uart_dsr_ni,
    .uart_dcd_ni,
    .uart_rin_ni,
    .i2c_sda_o,
    .i2c_sda_i,
    .i2c_sda_en_o,
    .i2c_scl_o,
    .i2c_scl_i,
    .i2c_scl_en_o,
    .spih_sck_o,
    .spih_sck_en_o,
    .spih_csb_o,
    .spih_csb_en_o,
    .spih_sd_o,
    .spih_sd_en_o,
    .spih_sd_i,
    .gpio_i,
    .gpio_o,
    .gpio_en_o,
    .apb_req_o,
    .apb_rsp_i,
    .slink_rcv_clk_i,
    .slink_rcv_clk_o,
    .slink_i,
    .slink_o,
    .axi_llc_mst_req_o,
    .axi_llc_mst_rsp_i,
    .id_i             (CheshireId),
    .floo_req_west_o  (cheshire_external_floo_req_west_o),
    .floo_rsp_west_i  (cheshire_external_floo_rsp_west_i),
    .floo_wide_west_o (cheshire_external_floo_wide_west_o),
    .floo_req_west_i  (cheshire_external_floo_req_west_i),
    .floo_rsp_west_o  (cheshire_external_floo_rsp_west_o),
    .floo_wide_west_i (cheshire_external_floo_wide_west_i),
    .floo_req_east_o  (floo_req_out[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_rsp_east_i  (floo_rsp_in[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_wide_east_o (floo_wide_out[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_req_east_i  (floo_req_in[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_rsp_east_o  (floo_rsp_out[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_wide_east_i (floo_wide_in[CheshirePhysicalId.x][CheshirePhysicalId.y][East]),
    .floo_req_south_o (cheshire_external_floo_req_south_o),
    .floo_rsp_south_i (cheshire_external_floo_rsp_south_i),
    .floo_wide_south_o(cheshire_external_floo_wide_south_o),
    .floo_req_south_i (cheshire_external_floo_req_south_i),
    .floo_rsp_south_o (cheshire_external_floo_rsp_south_o),
    .floo_wide_south_i(cheshire_external_floo_wide_south_i)
  );
  assign floo_req_out[CheshirePhysicalId.x][CheshirePhysicalId.y][North]  = '0;
  assign floo_rsp_out[CheshirePhysicalId.x][CheshirePhysicalId.y][North]  = '0;
  assign floo_wide_out[CheshirePhysicalId.x][CheshirePhysicalId.y][North] = '0;
  // The Cheshire West link goes to the dummy tile inside the memory controller through
  // the `cheshire_external_floo_*_west_*` ports, so its mesh slot is unused.
  assign floo_req_out[CheshirePhysicalId.x][CheshirePhysicalId.y][West]   = '0;
  assign floo_rsp_out[CheshirePhysicalId.x][CheshirePhysicalId.y][West]   = '0;
  assign floo_wide_out[CheshirePhysicalId.x][CheshirePhysicalId.y][West]  = '0;

  assign floo_req_out[CheshirePhysicalId.x][CheshirePhysicalId.y][South]
  = memctrl_external_floo_req_south_i;
  assign memctrl_external_floo_rsp_south_o
  = floo_rsp_in[CheshirePhysicalId.x][CheshirePhysicalId.y][South];
  assign floo_wide_out[CheshirePhysicalId.x][CheshirePhysicalId.y][South]
  = memctrl_external_floo_wide_south_i;
  assign memctrl_external_floo_req_south_o
  = floo_req_in[CheshirePhysicalId.x][CheshirePhysicalId.y][South];
  assign floo_rsp_out[CheshirePhysicalId.x][CheshirePhysicalId.y][South]
  = memctrl_external_floo_rsp_south_i;
  assign memctrl_external_floo_wide_south_o
  = floo_wide_in[CheshirePhysicalId.x][CheshirePhysicalId.y][South];

  //////////////
  // Mem tile //
  //////////////

  for (genvar m = 0; m < NumMemTiles; m++) begin : gen_memtile
    localparam logic [$bits(sam_idx_e)-1:0] MemTileSamIdx = L2SpmNumAddrRules * m + L2Spm0SamIdx;
    localparam id_t MemTileId = CollectiveSam[MemTileSamIdx].idx.id;
    localparam id_t MemTilePhysicalId = SamPhysical[MemTileSamIdx].idx;
    localparam int MemTileX = int'(MemTilePhysicalId.x);
    localparam int MemTileY = int'(MemTilePhysicalId.y);
    // Per-tile L2 SPM size
    localparam int unsigned MemTileSpmSize = mem_tile_size(m);

    if (MemTileSpmSize == MemTileSizeSmall) begin : gen_memtile_impl
      mem_tile_small #(
`ifndef TARGET_SYNTHESIS
        .MemTileId(int'(m))
`endif
      ) i_mem_tile (
        .clk_i,
        .rst_ni,
        .test_enable_i   (test_mode_i),
        .clk_rst_bypass_i(clk_rst_bypass_i),
        .id_i            (MemTileId),
        .samidx_i        (MemTileSamIdx),
        .floo_req_o      (floo_req_out[MemTileX][MemTileY]),
        .floo_rsp_i      (floo_rsp_in[MemTileX][MemTileY]),
        .floo_wide_o     (floo_wide_out[MemTileX][MemTileY]),
        .floo_req_i      (floo_req_in[MemTileX][MemTileY]),
        .floo_rsp_o      (floo_rsp_out[MemTileX][MemTileY]),
        .floo_wide_i     (floo_wide_in[MemTileX][MemTileY])
      );
    end else if (MemTileSpmSize == MemTileSizeLarge) begin : gen_memtile_impl
      mem_tile_large #(
`ifndef TARGET_SYNTHESIS
        .MemTileId(int'(m))
`endif
      ) i_mem_tile (
        .clk_i,
        .rst_ni,
        .test_enable_i   (test_mode_i),
        .clk_rst_bypass_i(clk_rst_bypass_i),
        .id_i            (MemTileId),
        .samidx_i        (MemTileSamIdx),
        .floo_req_o      (floo_req_out[MemTileX][MemTileY]),
        .floo_rsp_i      (floo_rsp_in[MemTileX][MemTileY]),
        .floo_wide_o     (floo_wide_out[MemTileX][MemTileY]),
        .floo_req_i      (floo_req_in[MemTileX][MemTileY]),
        .floo_rsp_o      (floo_rsp_out[MemTileX][MemTileY]),
        .floo_wide_i     (floo_wide_in[MemTileX][MemTileY])
      );
    end else begin : gen_memtile_impl
      // Only the two hard-coded mem tile flavours exist, so a SAM window whose
      // size matches neither has no implementation to instantiate. Fail at
      // elaboration instead of silently leaving the tile out of the NoC.
      $fatal(
          1,
          "[gwaihir_top] Mem tile %0d has unsupported SPM size 0x%0h (expected 0x%0h or 0x%0h).",
          m,
          MemTileSpmSize,
          MemTileSizeSmall,
          MemTileSizeLarge
      );
    end
  end

  ////////////////
  // UCIe tiles //
  ////////////////

  localparam int Ucie0X = int'(SamPhysical[Ucie0SamIdx].idx.x);
  localparam int Ucie0Y = int'(SamPhysical[Ucie0SamIdx].idx.y);
  localparam int Ucie1X = int'(SamPhysical[Ucie1SamIdx].idx.x);
  localparam int Ucie1Y = int'(SamPhysical[Ucie1SamIdx].idx.y);

  // Each UCIe tile is merged with the dummy tile above it into one macro.
  localparam int Ucie0DummyY = Ucie0Y + 1;
  localparam int Ucie1DummyY = Ucie1Y + 1;

  // Ports of the left macro that the macro does not expose.
  for (genvar d = int'(North); d <= int'(West); d++) begin : gen_ucie0_unused_out
    localparam route_direction_e Dir = route_direction_e'(d);
    if (Dir != East) begin : gen_ucie
      assign floo_req_out[Ucie0X][Ucie0Y][Dir]  = '0;
      assign floo_rsp_out[Ucie0X][Ucie0Y][Dir]  = '0;
      assign floo_wide_out[Ucie0X][Ucie0Y][Dir] = '0;
    end
    if (Dir != North && Dir != East) begin : gen_dummy
      assign floo_req_out[Ucie0X][Ucie0DummyY][Dir]  = '0;
      assign floo_rsp_out[Ucie0X][Ucie0DummyY][Dir]  = '0;
      assign floo_wide_out[Ucie0X][Ucie0DummyY][Dir] = '0;
    end
  end

  // Ports of the right macro that the macro does not expose.
  for (genvar d = int'(North); d <= int'(West); d++) begin : gen_ucie1_unused_out
    localparam route_direction_e Dir = route_direction_e'(d);
    if (Dir != West) begin : gen_ucie
      assign floo_req_out[Ucie1X][Ucie1Y][Dir]  = '0;
      assign floo_rsp_out[Ucie1X][Ucie1Y][Dir]  = '0;
      assign floo_wide_out[Ucie1X][Ucie1Y][Dir] = '0;
    end
    if (Dir != North && Dir != West) begin : gen_dummy
      assign floo_req_out[Ucie1X][Ucie1DummyY][Dir]  = '0;
      assign floo_rsp_out[Ucie1X][Ucie1DummyY][Dir]  = '0;
      assign floo_wide_out[Ucie1X][Ucie1DummyY][Dir] = '0;
    end
  end

  ////////////////
  // PCIe tile  //
  ////////////////

  localparam id_t PCIeId = Sam[PcieSamIdx].idx;
  localparam id_t PCIeTilePhysicalId = SamPhysical[PcieSamIdx].idx;
  localparam int PCIeTileX = int'(PCIeTilePhysicalId.x);
  localparam int PCIeTileY = int'(PCIeTilePhysicalId.y);

  pcie_tile i_pcie_tile (
    .clk_i            (clk_i),
    .rst_ni           (rst_ni),
    .test_enable_i    (test_mode_i),
    .pcie_refclk_n,
    .pcie_refclk_p,
    .pcie_button_rst_ni,
    .pcie_rx_p,
    .pcie_rx_n,
    .pcie_tx_p,
    .pcie_tx_n,
    .test_clk_en_i    (pcie_test_clk_en_i),
    .test_coreclk_i   (pcie_test_coreclk_i),
    .test_rst_en_i    (pcie_test_rst_en_i),
    .test_rst_n_i     (pcie_test_rst_n_i),
    .test_phy_rst_n_i (pcie_test_phy_rst_n_i),
    .jtag_phys_tdi_i  (pcie_jtag_phys_tdi_i),
    .jtag_phys_tck_i  (pcie_jtag_phys_tck_i),
    .jtag_phys_tms_i  (pcie_jtag_phys_tms_i),
    .jtag_phys_trst_ni(pcie_jtag_phys_trst_ni),
    .jtag_phys_tdo_o  (pcie_jtag_phys_tdo_o),
    .id_i             (PCIeId),
    .floo_req_east_o  (floo_req_out[PCIeTileX][PCIeTileY][East]),
    .floo_rsp_east_i  (floo_rsp_in[PCIeTileX][PCIeTileY][East]),
    .floo_wide_east_o (floo_wide_out[PCIeTileX][PCIeTileY][East]),
    .floo_req_east_i  (floo_req_in[PCIeTileX][PCIeTileY][East]),
    .floo_rsp_east_o  (floo_rsp_out[PCIeTileX][PCIeTileY][East]),
    .floo_wide_east_i (floo_wide_in[PCIeTileX][PCIeTileY][East]),
    .floo_req_south_o (floo_req_out[PCIeTileX][PCIeTileY][South]),
    .floo_rsp_south_i (floo_rsp_in[PCIeTileX][PCIeTileY][South]),
    .floo_wide_south_o(floo_wide_out[PCIeTileX][PCIeTileY][South]),
    .floo_req_south_i (floo_req_in[PCIeTileX][PCIeTileY][South]),
    .floo_rsp_south_o (floo_rsp_out[PCIeTileX][PCIeTileY][South]),
    .floo_wide_south_i(floo_wide_in[PCIeTileX][PCIeTileY][South])
  );
  assign floo_req_out[PCIeTileX][PCIeTileY][West]   = '0;
  assign floo_rsp_out[PCIeTileX][PCIeTileY][West]   = '0;
  assign floo_wide_out[PCIeTileX][PCIeTileY][West]  = '0;
  assign floo_req_out[PCIeTileX][PCIeTileY][North]  = '0;
  assign floo_rsp_out[PCIeTileX][PCIeTileY][North]  = '0;
  assign floo_wide_out[PCIeTileX][PCIeTileY][North] = '0;

  /////////////////////
  // TUM NPU tile  //
  /////////////////////

  localparam id_t TumNpuId = CollectiveSam[TumNpuSamIdx].idx.id;
  localparam id_t TumNpuPhysicalId = SamPhysical[TumNpuSamIdx].idx;
  localparam int TumNpuTileX = int'(TumNpuPhysicalId.x);
  localparam int TumNpuTileY = int'(TumNpuPhysicalId.y);
  localparam axi_wide_in_addr_t TumNpuBaseAddr = Sam[TumNpuSamIdx].start_addr;

  // TODO: route these to the PLIC / a `gw_tile_regs` block for the TUM_NPU tile.

  tum_npu_tile i_tum_npu_tile (
    .clk_i,
    .rst_ni,
    .test_enable_i(test_mode_i),
    .id_i         (TumNpuId),
    .irq_i        (1'b0),
    .halted_o     (),
    .fault_o      (),
    .wfi_o        (),

    .floo_req_east_o (tum_external_floo_req_east_o),
    .floo_rsp_east_i (tum_external_floo_rsp_east_i),
    .floo_wide_east_o(tum_external_floo_wide_east_o),
    .floo_req_east_i (tum_external_floo_req_east_i),
    .floo_rsp_east_o (tum_external_floo_rsp_east_o),
    .floo_wide_east_i(tum_external_floo_wide_east_i),

    .floo_req_south_o (floo_req_out[TumNpuTileX][TumNpuTileY][South]),
    .floo_rsp_south_i (floo_rsp_in[TumNpuTileX][TumNpuTileY][South]),
    .floo_wide_south_o(floo_wide_out[TumNpuTileX][TumNpuTileY][South]),
    .floo_req_south_i (floo_req_in[TumNpuTileX][TumNpuTileY][South]),
    .floo_rsp_south_o (floo_rsp_out[TumNpuTileX][TumNpuTileY][South]),
    .floo_wide_south_i(floo_wide_in[TumNpuTileX][TumNpuTileY][South]),

    .floo_req_west_o (floo_req_out[TumNpuTileX][TumNpuTileY][West]),
    .floo_rsp_west_i (floo_rsp_in[TumNpuTileX][TumNpuTileY][West]),
    .floo_wide_west_o(floo_wide_out[TumNpuTileX][TumNpuTileY][West]),
    .floo_req_west_i (floo_req_in[TumNpuTileX][TumNpuTileY][West]),
    .floo_rsp_west_o (floo_rsp_out[TumNpuTileX][TumNpuTileY][West]),
    .floo_wide_west_i(floo_wide_in[TumNpuTileX][TumNpuTileY][West])
  );

  // TUM NPU has no North port. Nothing drives this slot, so drive it here.
  assign floo_req_out[TumNpuTileX][TumNpuTileY][North]  = '0;
  assign floo_rsp_out[TumNpuTileX][TumNpuTileY][North]  = '0;
  assign floo_wide_out[TumNpuTileX][TumNpuTileY][North] = '0;
  assign floo_req_out[TumNpuTileX][TumNpuTileY][East]   = '0;
  assign floo_wide_out[TumNpuTileX][TumNpuTileY][East]  = '0;
  assign floo_rsp_out[TumNpuTileX][TumNpuTileY][East]   = '0;

  ////////////////
  // Dummy tile //
  ////////////////

  // Get coordinates of the cluster tiles that need to connect to
  // the external (i.e. internal to memory controller) dummy tiles
  localparam int C11X = int'(SamPhysical[ClusterX2Y3SamIdx].idx.x);
  localparam int C11Y = int'(SamPhysical[ClusterX2Y3SamIdx].idx.y);
  localparam int C07X = int'(SamPhysical[ClusterX1Y3SamIdx].idx.x);
  localparam int C07Y = int'(SamPhysical[ClusterX1Y3SamIdx].idx.y);

  // Spot the offset of the dummy tiles above the clusters that
  // connect through the LPDDR
  localparam int C11DummyY = C11Y + 1;
  localparam int C07DummyY = C07Y + 1;

  for (genvar d = 0; d < NumDummyTiles; d++) begin : gen_dummytiles

    localparam id_t DummyTileId = DummyIdx[d];
    localparam int DummyTileX = int'(DummyPhysicalIdx[d].x);
    localparam int DummyTileY = int'(DummyPhysicalIdx[d].y);

    // The dummy tiles above the UCIe tiles are part of the UCIe tile macros.
    if (DummyTileX == Ucie0X && DummyTileY == Ucie0DummyY) begin : gen_ucie_left
      ucie_tile_left i_ucie_tile0 (
        .clk_i,
        .rst_ni,
        .clk_rst_bypass_i,
        .test_enable_i          (test_mode_i),
        .id_i                   (Sam[Ucie0SamIdx].idx),
        .dummy_id_i             (DummyTileId),
        // ucie0 (chiplet0) ingress is pass-through.
        .ucie_id_i              (1'b0),
        .samidx_i               (Ucie0SamIdx),
        .floo_req_dummy_north_o (floo_req_out[Ucie0X][Ucie0DummyY][North]),
        .floo_rsp_dummy_north_i (floo_rsp_in[Ucie0X][Ucie0DummyY][North]),
        .floo_wide_dummy_north_o(floo_wide_out[Ucie0X][Ucie0DummyY][North]),
        .floo_req_dummy_north_i (floo_req_in[Ucie0X][Ucie0DummyY][North]),
        .floo_rsp_dummy_north_o (floo_rsp_out[Ucie0X][Ucie0DummyY][North]),
        .floo_wide_dummy_north_i(floo_wide_in[Ucie0X][Ucie0DummyY][North]),
        .floo_req_dummy_east_o  (floo_req_out[Ucie0X][Ucie0DummyY][East]),
        .floo_rsp_dummy_east_i  (floo_rsp_in[Ucie0X][Ucie0DummyY][East]),
        .floo_wide_dummy_east_o (floo_wide_out[Ucie0X][Ucie0DummyY][East]),
        .floo_req_dummy_east_i  (floo_req_in[Ucie0X][Ucie0DummyY][East]),
        .floo_rsp_dummy_east_o  (floo_rsp_out[Ucie0X][Ucie0DummyY][East]),
        .floo_wide_dummy_east_i (floo_wide_in[Ucie0X][Ucie0DummyY][East]),
        .floo_req_ucie_east_o   (floo_req_out[Ucie0X][Ucie0Y][East]),
        .floo_rsp_ucie_east_i   (floo_rsp_in[Ucie0X][Ucie0Y][East]),
        .floo_wide_ucie_east_o  (floo_wide_out[Ucie0X][Ucie0Y][East]),
        .floo_req_ucie_east_i   (floo_req_in[Ucie0X][Ucie0Y][East]),
        .floo_rsp_ucie_east_o   (floo_rsp_out[Ucie0X][Ucie0Y][East]),
        .floo_wide_ucie_east_i  (floo_wide_in[Ucie0X][Ucie0Y][East]),
        // UCIe bumps
        .ucie_refclk_i          (ucie_refclk_i[0]),
        .ucie_txckp_o           (ucie_txckp_o[0]),
        .ucie_txckn_o           (ucie_txckn_o[0]),
        .ucie_txdata_o          (ucie_txdata_o[0]),
        .ucie_txtrk_o           (ucie_txtrk_o[0]),
        .ucie_txvld_o           (ucie_txvld_o[0]),
        .ucie_rxckp_i           (ucie_rxckp_i[0]),
        .ucie_rxckn_i           (ucie_rxckn_i[0]),
        .ucie_rxdata_i          (ucie_rxdata_i[0]),
        .ucie_rxtrk_i           (ucie_rxtrk_i[0]),
        .ucie_rxvld_i           (ucie_rxvld_i[0]),
        .ucie_txclksb_o         (ucie_txclksb_o[0]),
        .ucie_txdatasb_o        (ucie_txdatasb_o[0]),
        .ucie_rxclksb_i         (ucie_rxclksb_i[0]),
        .ucie_rxdatasb_i        (ucie_rxdatasb_i[0])
      );
    end else if (DummyTileX == Ucie1X && DummyTileY == Ucie1DummyY) begin : gen_ucie_right
      ucie_tile_right i_ucie_tile1 (
        .clk_i,
        .rst_ni,
        .clk_rst_bypass_i,
        .test_enable_i          (test_mode_i),
        .id_i                   (Sam[Ucie1SamIdx].idx),
        .dummy_id_i             (DummyTileId),
        // ucie1 (chiplet1) ingress applies the half-shift.
        .ucie_id_i              (1'b1),
        .samidx_i               (Ucie1SamIdx),
        .floo_req_dummy_north_o (floo_req_out[Ucie1X][Ucie1DummyY][North]),
        .floo_rsp_dummy_north_i (floo_rsp_in[Ucie1X][Ucie1DummyY][North]),
        .floo_wide_dummy_north_o(floo_wide_out[Ucie1X][Ucie1DummyY][North]),
        .floo_req_dummy_north_i (floo_req_in[Ucie1X][Ucie1DummyY][North]),
        .floo_rsp_dummy_north_o (floo_rsp_out[Ucie1X][Ucie1DummyY][North]),
        .floo_wide_dummy_north_i(floo_wide_in[Ucie1X][Ucie1DummyY][North]),
        .floo_req_dummy_west_o  (floo_req_out[Ucie1X][Ucie1DummyY][West]),
        .floo_rsp_dummy_west_i  (floo_rsp_in[Ucie1X][Ucie1DummyY][West]),
        .floo_wide_dummy_west_o (floo_wide_out[Ucie1X][Ucie1DummyY][West]),
        .floo_req_dummy_west_i  (floo_req_in[Ucie1X][Ucie1DummyY][West]),
        .floo_rsp_dummy_west_o  (floo_rsp_out[Ucie1X][Ucie1DummyY][West]),
        .floo_wide_dummy_west_i (floo_wide_in[Ucie1X][Ucie1DummyY][West]),
        .floo_req_ucie_west_o   (floo_req_out[Ucie1X][Ucie1Y][West]),
        .floo_rsp_ucie_west_i   (floo_rsp_in[Ucie1X][Ucie1Y][West]),
        .floo_wide_ucie_west_o  (floo_wide_out[Ucie1X][Ucie1Y][West]),
        .floo_req_ucie_west_i   (floo_req_in[Ucie1X][Ucie1Y][West]),
        .floo_rsp_ucie_west_o   (floo_rsp_out[Ucie1X][Ucie1Y][West]),
        .floo_wide_ucie_west_i  (floo_wide_in[Ucie1X][Ucie1Y][West]),
        // UCIe bumps
        .ucie_refclk_i          (ucie_refclk_i[1]),
        .ucie_txckp_o           (ucie_txckp_o[1]),
        .ucie_txckn_o           (ucie_txckn_o[1]),
        .ucie_txdata_o          (ucie_txdata_o[1]),
        .ucie_txtrk_o           (ucie_txtrk_o[1]),
        .ucie_txvld_o           (ucie_txvld_o[1]),
        .ucie_rxckp_i           (ucie_rxckp_i[1]),
        .ucie_rxckn_i           (ucie_rxckn_i[1]),
        .ucie_rxdata_i          (ucie_rxdata_i[1]),
        .ucie_rxtrk_i           (ucie_rxtrk_i[1]),
        .ucie_rxvld_i           (ucie_rxvld_i[1]),
        .ucie_txclksb_o         (ucie_txclksb_o[1]),
        .ucie_txdatasb_o        (ucie_txdatasb_o[1]),
        .ucie_rxclksb_i         (ucie_rxclksb_i[1]),
        .ucie_rxdatasb_i        (ucie_rxdatasb_i[1])
      );
    end else if (DummyTileX == C07X && DummyTileY == C07DummyY) begin : gen_ext_dummy_x2y4_link
      // The router of this dummy tile lives in the external memory controller. Only the
      // South link (towards cluster C07) is routed through the top-level ports: the West
      // link (TUM NPU tile) and the East link (dummy X3Y4) are wired directly inside the
      // memory controller, and North is the mesh border. The tile sees the mesh through
      // `floo_*_in` and drives it through `floo_*_out`, exactly like `dummy_tile` would.
      assign ext_dummy_x2y4_id_o = DummyTileId;
      assign ext_dummy_x2y4_floo_req_o = floo_req_in[DummyTileX][DummyTileY][South];
      assign ext_dummy_x2y4_floo_rsp_o = floo_rsp_in[DummyTileX][DummyTileY][South];
      assign ext_dummy_x2y4_floo_wide_o = floo_wide_in[DummyTileX][DummyTileY][South];
      assign floo_req_out[DummyTileX][DummyTileY][South] = ext_dummy_x2y4_floo_req_i;
      assign floo_rsp_out[DummyTileX][DummyTileY][South] = ext_dummy_x2y4_floo_rsp_i;
      assign floo_wide_out[DummyTileX][DummyTileY][South] = ext_dummy_x2y4_floo_wide_i;
      // Nothing in the top level drives the remaining links of this slot.
      for (genvar dir = int'(North); dir <= int'(West); dir++) begin : gen_ext_dummy_tie_off
        if (route_direction_e'(dir) != South) begin : gen_tie_off
          assign floo_req_out[DummyTileX][DummyTileY][dir]  = '0;
          assign floo_rsp_out[DummyTileX][DummyTileY][dir]  = '0;
          assign floo_wide_out[DummyTileX][DummyTileY][dir] = '0;
        end
      end
    end else if (DummyTileX == C11X && DummyTileY == C11DummyY) begin : gen_ext_dummy_x3y4_link
      // Same as above: only the South link (towards cluster C11) goes through the top-level
      // ports; West (dummy X2Y4) and East (Cheshire) are wired inside the memory controller.
      assign ext_dummy_x3y4_id_o = DummyTileId;
      assign ext_dummy_x3y4_floo_req_o = floo_req_in[DummyTileX][DummyTileY][South];
      assign ext_dummy_x3y4_floo_rsp_o = floo_rsp_in[DummyTileX][DummyTileY][South];
      assign ext_dummy_x3y4_floo_wide_o = floo_wide_in[DummyTileX][DummyTileY][South];
      assign floo_req_out[DummyTileX][DummyTileY][South] = ext_dummy_x3y4_floo_req_i;
      assign floo_rsp_out[DummyTileX][DummyTileY][South] = ext_dummy_x3y4_floo_rsp_i;
      assign floo_wide_out[DummyTileX][DummyTileY][South] = ext_dummy_x3y4_floo_wide_i;
      for (genvar dir = int'(North); dir <= int'(West); dir++) begin : gen_ext_dummy_tie_off
        if (route_direction_e'(dir) != South) begin : gen_tie_off
          assign floo_req_out[DummyTileX][DummyTileY][dir]  = '0;
          assign floo_rsp_out[DummyTileX][DummyTileY][dir]  = '0;
          assign floo_wide_out[DummyTileX][DummyTileY][dir] = '0;
        end
      end
    end else begin : gen_dummy
      dummy_tile i_dummy_tile (
        .clk_i,
        .rst_ni,
        .test_enable_i(test_mode_i),
        .id_i         (DummyTileId),
        .floo_req_o   (floo_req_out[DummyTileX][DummyTileY]),
        .floo_rsp_i   (floo_rsp_in[DummyTileX][DummyTileY]),
        .floo_wide_o  (floo_wide_out[DummyTileX][DummyTileY]),
        .floo_req_i   (floo_req_in[DummyTileX][DummyTileY]),
        .floo_rsp_o   (floo_rsp_out[DummyTileX][DummyTileY]),
        .floo_wide_i  (floo_wide_in[DummyTileX][DummyTileY])
      );
    end
  end

  /////////////////////
  // NoC Connections //
  /////////////////////

  for (genvar x = 0; x < MeshDim.x; x++) begin : gen_x
    for (genvar y = 0; y < MeshDim.y; y++) begin : gen_y
      for (genvar d = int'(North); d <= int'(West); d++) begin : gen_dir
        localparam route_direction_e Dir = route_direction_e'(d);
        if (is_tie_off(x, y, Dir)) begin : gen_tie_off
          assign floo_req_in[x][y][Dir]  = '0;
          assign floo_rsp_in[x][y][Dir]  = '0;
          assign floo_wide_in[x][y][Dir] = '0;
        end else begin : gen_con
          localparam int Xn = neighbor_x(x, Dir);
          localparam int Yn = neighbor_y(y, Dir);
          localparam route_direction_e Dirn = opposite_dir(Dir);
          assign floo_req_in[x][y][Dir]  = floo_req_out[Xn][Yn][Dirn];
          assign floo_rsp_in[x][y][Dir]  = floo_rsp_out[Xn][Yn][Dirn];
          assign floo_wide_in[x][y][Dir] = floo_wide_out[Xn][Yn][Dirn];
        end
      end
    end
  end

endmodule
