// Copyright 2025 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Author: Tim Fischer <fischeti@iis.ee.ethz.ch>

`include "axi/assign.svh"

module h_tile
  import floo_pkg::*;
  import floo_gwaihir_noc_pkg::*;
  import htile_snitch_cluster_wrapper_pkg::*;
  import gwaihir_pkg::*;
(
  input logic clk_i,
  input logic rst_ni,
  input logic test_enable_i,
  input logic clk_rst_bypass_i,

  // Cluster ports
  input logic [htile_snitch_cluster_wrapper_pkg::NrCores-1:0] debug_req_i,
  input logic [htile_snitch_cluster_wrapper_pkg::NrCores-1:0] meip_i,
  input logic [htile_snitch_cluster_wrapper_pkg::NrCores-1:0] mtip_i,
  input logic [htile_snitch_cluster_wrapper_pkg::NrCores-1:0] msip_i,
  input logic [9:0] hart_base_id_i,
  input htile_snitch_cluster_wrapper_pkg::addr_t cluster_base_addr_i,
  input htile_snitch_cluster_wrapper_pkg::addr_t cluster_base_offset_i,

  // Chimney ports
  input id_t id_i,

  // Router ports
  output floo_req_t  floo_req_west_o,
  input  floo_rsp_t  floo_rsp_west_i,
  output floo_wide_t floo_wide_west_o,
  input  floo_req_t  floo_req_west_i,
  output floo_rsp_t  floo_rsp_west_o,
  input  floo_wide_t floo_wide_west_i,
  output floo_req_t  floo_req_south_o,
  input  floo_rsp_t  floo_rsp_south_i,
  output floo_wide_t floo_wide_south_o,
  input  floo_req_t  floo_req_south_i,
  output floo_rsp_t  floo_rsp_south_o,
  input  floo_wide_t floo_wide_south_i
);

  // Tile-specific reset and clock signals
  logic tile_clk;
  logic tile_rst_n;

  typedef enum int unsigned {
    Cluster       = 'd0,
    TileCfg       = 'd1,
    NumDemuxPorts = 'd2
  } axi_demux_sel_e;

  typedef logic [AxiCfgN.AddrWidth-1:0] addr_t;
  typedef struct packed {
    int unsigned idx;
    addr_t       start_addr;
    addr_t       end_addr;
  } addr_rule_t;

  // NOTE(fischeti): This is approximate since it does not include the
  // actual address range for this exact tile, but it is sufficient since
  // the NoC will take care of routing the request to the correct tile.
  localparam int unsigned NumTileAddrMapRules = 1;
  localparam addr_rule_t [NumTileAddrMapRules-1:0] TileAddrMap = '{
      '{
          idx: TileCfg,
          start_addr: Sam[HtileConfigSamIdx].start_addr,
          end_addr: Sam[HtileConfigSamIdx].end_addr
      }
  };
  localparam int unsigned NumTileApbAddrMapRules = 1;
  localparam addr_rule_t [NumTileApbAddrMapRules-1:0] TileApbAddrMap = '{
      '{idx: 0, start_addr: '0, end_addr: '1}
  };

  logic aw_select, ar_select;

  htile_snitch_cluster_wrapper_pkg::narrow_in_req_t        chimney_narrow_out_req;
  htile_snitch_cluster_wrapper_pkg::narrow_in_resp_t       chimney_narrow_out_rsp;
  htile_snitch_cluster_wrapper_pkg::narrow_in_req_t  [1:0] axi_demux_out_req;
  htile_snitch_cluster_wrapper_pkg::narrow_in_resp_t [1:0] axi_demux_out_rsp;

  gw_tile_regs_pkg::gw_tile_regs__out_t hwif_out;

  floo_gwaihir_noc_pkg::axi_narrow_out_req_t tile_cfg_demux_req;
  floo_gwaihir_noc_pkg::axi_narrow_out_rsp_t tile_cfg_demux_rsp;
  tile_cfg_axi_lite_req_t                    tile_cfg_axi_lite_req;
  tile_cfg_axi_lite_resp_t                   tile_cfg_axi_lite_rsp;
  tile_cfg_axi_lite_32_req_t                 tile_cfg_axi_lite_32_req;
  tile_cfg_axi_lite_32_resp_t                tile_cfg_axi_lite_32_rsp;
  tile_cfg_apb_req_t                         tile_cfg_apb_req;
  tile_cfg_apb_resp_t                        tile_cfg_apb_rsp;

  ////////////////////
  // Snitch Cluster //
  ////////////////////

  htile_snitch_cluster_wrapper_pkg::narrow_in_req_t   cluster_narrow_in_req;
  htile_snitch_cluster_wrapper_pkg::narrow_in_resp_t  cluster_narrow_in_rsp;
  htile_snitch_cluster_wrapper_pkg::narrow_out_req_t  cluster_narrow_out_req;
  htile_snitch_cluster_wrapper_pkg::narrow_out_resp_t cluster_narrow_out_rsp;
  htile_snitch_cluster_wrapper_pkg::wide_out_req_t    cluster_wide_out_req;
  htile_snitch_cluster_wrapper_pkg::wide_out_resp_t   cluster_wide_out_rsp;
  htile_snitch_cluster_wrapper_pkg::wide_in_req_t     cluster_wide_in_req;
  htile_snitch_cluster_wrapper_pkg::wide_in_resp_t    cluster_wide_in_rsp;

  htile_snitch_cluster_wrapper_pkg::narrow_out_req_t cluster_narrow_ext_req;
  htile_snitch_cluster_wrapper_pkg::narrow_out_resp_t cluster_narrow_ext_rsp;
  htile_snitch_cluster_wrapper_pkg::tcdm_dma_req_t
      [htile_snitch_cluster_wrapper_pkg::NumExpWideTcdmPorts-1:0] cluster_tcdm_ext_req;
  htile_snitch_cluster_wrapper_pkg::tcdm_dma_rsp_t
      [htile_snitch_cluster_wrapper_pkg::NumExpWideTcdmPorts-1:0] cluster_tcdm_ext_rsp;

  cluster_narrow_out_dw_conv_req_t cluster_narrow_out_dw_conv_req, cluster_narrow_out_cut_req;
  cluster_narrow_out_dw_conv_resp_t cluster_narrow_out_dw_conv_rsp, cluster_narrow_out_cut_rsp;

  hwpectrl_req_t hwpectrl_req;
  hwpectrl_rsp_t hwpectrl_rsp;

  logic [NrCores-1:0] mxip;


  htile_snitch_cluster_wrapper i_cluster (
    .clk_i                 (tile_clk),
    .rst_ni                (tile_rst_n),
    .debug_req_i,
    .meip_i,
    .mtip_i,
    .msip_i,
    .hart_base_id_i        (snitch_pkg::hart_id_t'(hart_base_id_i)),
    .cluster_base_addr_i,
    .cluster_base_offset_i,
    .mxip_i                (mxip),
    .clk_d2_bypass_i       ('0),
    .sram_cfg_tcdm_i       ('0),
    .sram_cfg_icache_tag_i ('0),
    .sram_cfg_icache_data_i('0),
    .narrow_in_req_i       (cluster_narrow_in_req),
    .narrow_in_resp_o      (cluster_narrow_in_rsp),
    .narrow_out_req_o      (cluster_narrow_out_req),
    .narrow_out_resp_i     (cluster_narrow_out_rsp),
    .wide_out_req_o        (cluster_wide_out_req),
    .wide_out_resp_i       (cluster_wide_out_rsp),
    .wide_in_req_i         (cluster_wide_in_req),
    .wide_in_resp_o        (cluster_wide_in_rsp),
    .narrow_ext_req_o      (cluster_narrow_ext_req),
    .narrow_ext_resp_i     (cluster_narrow_ext_rsp),
    .tcdm_ext_req_i        (cluster_tcdm_ext_req),
    .tcdm_ext_resp_o       (cluster_tcdm_ext_rsp),
    .dca_req_i             ('0),
    .dca_rsp_o             (),
    .x_issue_req_o         (),
    .x_issue_resp_i        ('0),
    .x_issue_valid_o       (),
    .x_issue_ready_i       ('0),
    .x_register_o          (),
    .x_register_valid_o    (),
    .x_register_ready_i    ('0),
    .x_commit_o            (),
    .x_commit_valid_o      (),
    .x_result_i            ('0),
    .x_result_valid_i      ('0),
    .x_result_ready_o      ()
  );

  if (UseHtileHWPE) begin : gen_surya
    // A misaligned Surya port carries one bank word more than its data.
    localparam int unsigned SuryaTcdmWidth = surya_hwpe_pkg::TotBw +
        (surya_hwpe_pkg::MisalignedAccesses ? surya_hwpe_pkg::BankBitwidth : 0);

    // A lane select is one cycle faster than axi_dw_converter. The HWPE registers take 32-bit
    // accesses only, so one 32-bit lane of the 64-bit narrow port is enough.
    localparam int unsigned NarrowWidth = htile_snitch_cluster_wrapper_pkg::NarrowDataWidth;
    localparam int unsigned NarrowStrbWidth = NarrowWidth / 8;
    localparam int unsigned HWPECtrlStrbWidth = HWPECtrlDataWidth / 8;
    logic sel_upper_w;
    assign sel_upper_w = |cluster_narrow_ext_req.w.strb[NarrowStrbWidth-1:HWPECtrlStrbWidth];

    assign cluster_narrow_out_dw_conv_req.aw = cluster_narrow_ext_req.aw;
    assign cluster_narrow_out_dw_conv_req.aw_valid = cluster_narrow_ext_req.aw_valid;
    assign cluster_narrow_out_dw_conv_req.w.data   = sel_upper_w ?
        cluster_narrow_ext_req.w.data[NarrowWidth-1:HWPECtrlDataWidth] :
        cluster_narrow_ext_req.w.data[HWPECtrlDataWidth-1:0];
    assign cluster_narrow_out_dw_conv_req.w.strb   = sel_upper_w ?
        cluster_narrow_ext_req.w.strb[NarrowStrbWidth-1:HWPECtrlStrbWidth] :
        cluster_narrow_ext_req.w.strb[HWPECtrlStrbWidth-1:0];
    assign cluster_narrow_out_dw_conv_req.w.last = cluster_narrow_ext_req.w.last;
    assign cluster_narrow_out_dw_conv_req.w.user = cluster_narrow_ext_req.w.user;
    assign cluster_narrow_out_dw_conv_req.w_valid = cluster_narrow_ext_req.w_valid;
    assign cluster_narrow_out_dw_conv_req.b_ready = cluster_narrow_ext_req.b_ready;
    assign cluster_narrow_out_dw_conv_req.ar = cluster_narrow_ext_req.ar;
    assign cluster_narrow_out_dw_conv_req.ar_valid = cluster_narrow_ext_req.ar_valid;
    assign cluster_narrow_out_dw_conv_req.r_ready = cluster_narrow_ext_req.r_ready;

    assign cluster_narrow_ext_rsp.aw_ready = cluster_narrow_out_dw_conv_rsp.aw_ready;
    assign cluster_narrow_ext_rsp.ar_ready = cluster_narrow_out_dw_conv_rsp.ar_ready;
    assign cluster_narrow_ext_rsp.w_ready  = cluster_narrow_out_dw_conv_rsp.w_ready;
    assign cluster_narrow_ext_rsp.b        = cluster_narrow_out_dw_conv_rsp.b;
    assign cluster_narrow_ext_rsp.b_valid  = cluster_narrow_out_dw_conv_rsp.b_valid;
    assign cluster_narrow_ext_rsp.r.id     = cluster_narrow_out_dw_conv_rsp.r.id;
    assign cluster_narrow_ext_rsp.r.data   = {2{cluster_narrow_out_dw_conv_rsp.r.data}};
    assign cluster_narrow_ext_rsp.r.resp   = cluster_narrow_out_dw_conv_rsp.r.resp;
    assign cluster_narrow_ext_rsp.r.last   = cluster_narrow_out_dw_conv_rsp.r.last;
    assign cluster_narrow_ext_rsp.r.user   = cluster_narrow_out_dw_conv_rsp.r.user;
    assign cluster_narrow_ext_rsp.r_valid  = cluster_narrow_out_dw_conv_rsp.r_valid;

    axi_cut #(
      .Bypass    (0),
      .aw_chan_t (htile_snitch_cluster_wrapper_pkg::narrow_out_aw_chan_t),
      .w_chan_t  (cluster_narrow_out_dw_conv_w_chan_t),
      .b_chan_t  (htile_snitch_cluster_wrapper_pkg::narrow_out_b_chan_t),
      .ar_chan_t (htile_snitch_cluster_wrapper_pkg::narrow_out_ar_chan_t),
      .r_chan_t  (cluster_narrow_out_dw_conv_r_chan_t),
      .axi_req_t (cluster_narrow_out_dw_conv_req_t),
      .axi_resp_t(cluster_narrow_out_dw_conv_resp_t)
    ) i_cut_ext_narrow_slv (
      .clk_i     (tile_clk),
      .rst_ni    (tile_rst_n),
      .slv_req_i (cluster_narrow_out_dw_conv_req),
      .slv_resp_o(cluster_narrow_out_dw_conv_rsp),
      .mst_req_o (cluster_narrow_out_cut_req),
      .mst_resp_i(cluster_narrow_out_cut_rsp)
    );

    axi_to_tcdm #(
      .AddrWidth(HWPECtrlAddrWidth),
      .DataWidth(HWPECtrlDataWidth),
      .IdWidth  (htile_snitch_cluster_wrapper_pkg::NarrowIdWidthOut),
      .UserWidth(htile_snitch_cluster_wrapper_pkg::NarrowUserWidth)
    ) i_axi_to_hwpe_ctrl (
      .clk_i     (tile_clk),
      .rst_ni    (tile_rst_n),
      .axi_req_i (cluster_narrow_out_cut_req),
      .axi_rsp_o (cluster_narrow_out_cut_rsp),
      .tcdm_req_o(hwpectrl_req),
      .tcdm_rsp_i(hwpectrl_rsp)
    );

    snitch_hwpe_subsystem_htile #(
      .tcdm_req_t        (htile_snitch_cluster_wrapper_pkg::tcdm_dma_req_t),
      .tcdm_rsp_t        (htile_snitch_cluster_wrapper_pkg::tcdm_dma_rsp_t),
      .periph_req_t      (hwpectrl_req_t),
      .periph_rsp_t      (hwpectrl_rsp_t),
      .HwpeDataWidth     (SuryaTcdmWidth),
      .SbWidth           (htile_snitch_cluster_wrapper_pkg::WideDataWidth),
      .MisalignedAccesses(1),
      .IdWidth           (htile_snitch_cluster_wrapper_pkg::NarrowIdWidthOut),
      .CtrlDataWidth     (HWPECtrlDataWidth),
      .NrCores           (NrCores),
      .Accelerator       (HwpeSurya),
      .UseDatamover      (UseHtileDatamover),
      .NumTcdmPorts      (htile_snitch_cluster_wrapper_pkg::NumExpWideTcdmPorts)
    ) i_snitch_hwpe_subsystem (
      .clk_i          (tile_clk),
      .rst_ni         (tile_rst_n),
      .test_mode_i    (1'b0),
      .tcdm_req_o     (cluster_tcdm_ext_req),
      .tcdm_rsp_i     (cluster_tcdm_ext_rsp),
      .hwpe_ctrl_req_i(hwpectrl_req),
      .hwpe_ctrl_rsp_o(hwpectrl_rsp),
      .hwpe_evt_o     (mxip)
    );
  end else begin : gen_no_surya
    assign mxip                   = '0;
    assign cluster_tcdm_ext_req   = '0;
    assign cluster_narrow_ext_rsp = '0;
  end

  ////////////
  // Router //
  ////////////

  floo_req_t [Eject:North] router_floo_req_out, router_floo_req_in;
  floo_rsp_t [Eject:North] router_floo_rsp_out, router_floo_rsp_in;
  floo_wide_t [Eject:North] router_floo_wide_in;
  floo_wide_t [Eject:North] router_floo_wide_out;

  floo_nw_router #(
    .AxiCfgN       (AxiCfgN),
    .AxiCfgW       (AxiCfgW),
    .RouteAlgo     (RouteCfgNoMcast.RouteAlgo),
    .WideRwDecouple(WideRwDecouple),
    .VcImpl        (VcImpl),
    .NumRoutes     (5),
    .InFifoDepth   (2),
    .OutFifoDepth  (2),
    .id_t          (id_t),
    .hdr_t         (hdr_t),
    .floo_req_t    (floo_req_t),
    .floo_rsp_t    (floo_rsp_t),
    .floo_wide_t   (floo_wide_t)
  ) i_router (
    .clk_i,
    .rst_ni,
    .test_enable_i,
    .id_i,
    .id_route_map_i      ('0),
    .floo_req_i          (router_floo_req_in),
    .floo_rsp_o          (router_floo_rsp_out),
    .floo_req_o          (router_floo_req_out),
    .floo_rsp_i          (router_floo_rsp_in),
    .floo_wide_i         (router_floo_wide_in),
    .floo_wide_o         (router_floo_wide_out),
    // Wide Reduction offload port
    .offload_wide_req_o  (),
    .offload_wide_rsp_i  ('0),
    // Narrow Reduction offload port
    .offload_narrow_req_o(),
    .offload_narrow_rsp_i('0)
  );

  assign floo_req_west_o            = router_floo_req_out[West];
  assign floo_req_south_o           = router_floo_req_out[South];
  assign router_floo_req_in[West]   = floo_req_west_i;
  assign router_floo_req_in[North]  = '0;  // No North port in this tile
  assign router_floo_req_in[East]   = '0;  // No East port in this tile
  assign router_floo_req_in[South]  = floo_req_south_i;
  assign floo_rsp_west_o            = router_floo_rsp_out[West];
  assign floo_rsp_south_o           = router_floo_rsp_out[South];
  assign router_floo_rsp_in[West]   = floo_rsp_west_i;
  assign router_floo_rsp_in[North]  = '0;  // No North port in this tile
  assign router_floo_rsp_in[East]   = '0;  // No East port in this tile
  assign router_floo_rsp_in[South]  = floo_rsp_south_i;
  assign floo_wide_west_o           = router_floo_wide_out[West];
  assign floo_wide_south_o          = router_floo_wide_out[South];
  assign router_floo_wide_in[West]  = floo_wide_west_i;
  assign router_floo_wide_in[North] = '0;  // No North port in this tile
  assign router_floo_wide_in[East]  = '0;  // No East port in this tile
  assign router_floo_wide_in[South] = floo_wide_south_i;

  /////////////
  // Chimney //
  /////////////

  floo_nw_chimney #(
    .AxiCfgN             (floo_gwaihir_noc_pkg::AxiCfgN),
    .AxiCfgW             (floo_gwaihir_noc_pkg::AxiCfgW),
    .ChimneyCfgN         (floo_pkg::ChimneyDefaultCfg),
    .ChimneyCfgW         (floo_pkg::ChimneyDefaultCfg),
    .RouteCfg            (RouteCfgNoMcast),
    .AtopSupport         (1'b1),
    .WideRwDecouple      (floo_gwaihir_noc_pkg::WideRwDecouple),
    .VcImpl              (VcImpl),
    .MaxAtomicTxns       (3),
    .Sam                 (floo_gwaihir_noc_pkg::Sam),
    .id_t                (floo_gwaihir_noc_pkg::id_t),
    .rob_idx_t           (floo_gwaihir_noc_pkg::rob_idx_t),
    .hdr_t               (floo_gwaihir_noc_pkg::hdr_t),
    .sam_rule_t          (floo_gwaihir_noc_pkg::sam_rule_t),
    .axi_narrow_in_req_t (htile_snitch_cluster_wrapper_pkg::narrow_out_req_t),
    .axi_narrow_in_rsp_t (htile_snitch_cluster_wrapper_pkg::narrow_out_resp_t),
    .axi_narrow_out_req_t(htile_snitch_cluster_wrapper_pkg::narrow_in_req_t),
    .axi_narrow_out_rsp_t(htile_snitch_cluster_wrapper_pkg::narrow_in_resp_t),
    .axi_wide_in_req_t   (htile_snitch_cluster_wrapper_pkg::wide_out_req_t),
    .axi_wide_in_rsp_t   (htile_snitch_cluster_wrapper_pkg::wide_out_resp_t),
    .axi_wide_out_req_t  (htile_snitch_cluster_wrapper_pkg::wide_in_req_t),
    .axi_wide_out_rsp_t  (htile_snitch_cluster_wrapper_pkg::wide_in_resp_t),
    .floo_req_t          (floo_gwaihir_noc_pkg::floo_req_t),
    .floo_rsp_t          (floo_gwaihir_noc_pkg::floo_rsp_t),
    .floo_wide_t         (floo_gwaihir_noc_pkg::floo_wide_t),
    .sram_cfg_t          (htile_snitch_cluster_wrapper_pkg::sram_cfg_t)
  ) i_chimney (
    .clk_i               (clk_i),
    .rst_ni              (rst_ni),
    .test_enable_i,
    .id_i,
    .route_table_i       ('0),
    .sram_cfg_i          ('0),
    .axi_narrow_in_req_i (cluster_narrow_out_req),
    .axi_narrow_in_rsp_o (cluster_narrow_out_rsp),
    .axi_narrow_out_req_o(chimney_narrow_out_req),
    .axi_narrow_out_rsp_i(chimney_narrow_out_rsp),
    .axi_wide_in_req_i   (cluster_wide_out_req),
    .axi_wide_in_rsp_o   (cluster_wide_out_rsp),
    .axi_wide_out_req_o  (cluster_wide_in_req),
    .axi_wide_out_rsp_i  (cluster_wide_in_rsp),
    .floo_req_o          (router_floo_req_in[Eject]),
    .floo_rsp_o          (router_floo_rsp_in[Eject]),
    .floo_wide_o         (router_floo_wide_in[Eject]),
    .floo_req_i          (router_floo_req_out[Eject]),
    .floo_rsp_i          (router_floo_rsp_out[Eject]),
    .floo_wide_i         (router_floo_wide_out[Eject])
  );

  addr_decode #(
    .NoIndices(NumDemuxPorts),
    .NoRules  (NumTileAddrMapRules),
    .addr_t   (addr_t),
    .rule_t   (addr_rule_t)
  ) i_addr_decode_aw (
    .addr_i          (chimney_narrow_out_req.aw.addr),
    .addr_map_i      (TileAddrMap),
    .idx_o           (aw_select),
    .dec_valid_o     (),
    .dec_error_o     (),
    .en_default_idx_i(1'b1),
    .default_idx_i   ('0)
  );

  addr_decode #(
    .NoIndices(NumDemuxPorts),
    .NoRules  (NumTileAddrMapRules),
    .addr_t   (addr_t),
    .rule_t   (addr_rule_t)
  ) i_addr_decode_ar (
    .addr_i          (chimney_narrow_out_req.ar.addr),
    .addr_map_i      (TileAddrMap),
    .idx_o           (ar_select),
    .dec_valid_o     (),
    .dec_error_o     (),
    .en_default_idx_i(1'b1),
    .default_idx_i   ('0)
  );

  axi_demux #(
    .AxiIdWidth (AxiCfgN.OutIdWidth),
    .AtopSupport(1'b1),
    .aw_chan_t  (htile_snitch_cluster_wrapper_pkg::narrow_in_aw_chan_t),
    .w_chan_t   (htile_snitch_cluster_wrapper_pkg::narrow_in_w_chan_t),
    .b_chan_t   (htile_snitch_cluster_wrapper_pkg::narrow_in_b_chan_t),
    .ar_chan_t  (htile_snitch_cluster_wrapper_pkg::narrow_in_ar_chan_t),
    .r_chan_t   (htile_snitch_cluster_wrapper_pkg::narrow_in_r_chan_t),
    .axi_req_t  (htile_snitch_cluster_wrapper_pkg::narrow_in_req_t),
    .axi_resp_t (htile_snitch_cluster_wrapper_pkg::narrow_in_resp_t),
    .NoMstPorts (NumDemuxPorts),
    .MaxTrans   (floo_pkg::ChimneyDefaultCfg.MaxTxns),
    .AxiLookBits(AxiCfgN.OutIdWidth),
    .SpillAr    (1'b0),
    .SpillAw    (1'b0)
  ) i_axi_demux (
    .clk_i          (clk_i),
    .rst_ni         (rst_ni),
    .slv_req_i      (chimney_narrow_out_req),
    .slv_aw_select_i(aw_select),
    .slv_ar_select_i(ar_select),
    .slv_resp_o     (chimney_narrow_out_rsp),
    .mst_reqs_o     (axi_demux_out_req),
    .mst_resps_i    (axi_demux_out_rsp)
  );

  assign cluster_narrow_in_req      = axi_demux_out_req[Cluster];
  assign axi_demux_out_rsp[Cluster] = cluster_narrow_in_rsp;

  // The configuration register path does not make use of the wide collective
  // `user` field (it is only relevant for the collective/multicast path into
  // the cluster). Down-convert the demuxed request to the plain narrow AXI
  // type before the AXI-Lite conversion; the struct assign truncates the
  // collective `user` payload down to the plain AXI user width.
  `AXI_ASSIGN_REQ_STRUCT(tile_cfg_demux_req, axi_demux_out_req[TileCfg])
  `AXI_ASSIGN_RESP_STRUCT(axi_demux_out_rsp[TileCfg], tile_cfg_demux_rsp)

  axi_to_axi_lite #(
    .AxiAddrWidth   (AxiCfgN.AddrWidth),
    .AxiDataWidth   (AxiCfgN.DataWidth),
    .AxiIdWidth     (AxiCfgN.OutIdWidth),
    .AxiUserWidth   (AxiCfgN.UserWidth),
    .AxiMaxWriteTxns(floo_pkg::ChimneyDefaultCfg.MaxTxns),
    .AxiMaxReadTxns (floo_pkg::ChimneyDefaultCfg.MaxTxns),
    .full_req_t     (floo_gwaihir_noc_pkg::axi_narrow_out_req_t),
    .full_resp_t    (floo_gwaihir_noc_pkg::axi_narrow_out_rsp_t),
    .lite_req_t     (tile_cfg_axi_lite_req_t),
    .lite_resp_t    (tile_cfg_axi_lite_resp_t)
  ) i_axi_to_axi_lite_tile_cfg (
    .clk_i     (clk_i),
    .rst_ni    (rst_ni),
    .slv_req_i (tile_cfg_demux_req),
    .slv_resp_o(tile_cfg_demux_rsp),
    .mst_req_o (tile_cfg_axi_lite_req),
    .mst_resp_i(tile_cfg_axi_lite_rsp)
  );

  axi_lite_dw_converter #(
    .AxiAddrWidth       (AxiCfgN.AddrWidth),
    .AxiSlvPortDataWidth(AxiCfgN.DataWidth),
    .AxiMstPortDataWidth(gw_tile_regs_pkg::GW_TILE_REGS_DATA_WIDTH),
    .axi_lite_aw_t      (tile_cfg_axi_lite_aw_chan_t),
    .axi_lite_slv_w_t   (tile_cfg_axi_lite_w_chan_t),
    .axi_lite_mst_w_t   (tile_cfg_axi_lite_32_w_chan_t),
    .axi_lite_b_t       (tile_cfg_axi_lite_b_chan_t),
    .axi_lite_ar_t      (tile_cfg_axi_lite_ar_chan_t),
    .axi_lite_slv_r_t   (tile_cfg_axi_lite_r_chan_t),
    .axi_lite_mst_r_t   (tile_cfg_axi_lite_32_r_chan_t),
    .axi_lite_slv_req_t (tile_cfg_axi_lite_req_t),
    .axi_lite_slv_res_t (tile_cfg_axi_lite_resp_t),
    .axi_lite_mst_req_t (tile_cfg_axi_lite_32_req_t),
    .axi_lite_mst_res_t (tile_cfg_axi_lite_32_resp_t)
  ) i_axi_lite_dw_converter_tile_cfg (
    .clk_i    (clk_i),
    .rst_ni   (rst_ni),
    .slv_req_i(tile_cfg_axi_lite_req),
    .slv_res_o(tile_cfg_axi_lite_rsp),
    .mst_req_o(tile_cfg_axi_lite_32_req),
    .mst_res_i(tile_cfg_axi_lite_32_rsp)
  );

  axi_lite_to_apb #(
    .NoApbSlaves    (1),
    .NoRules        (NumTileApbAddrMapRules),
    .AddrWidth      (AxiCfgN.AddrWidth),
    .DataWidth      (gw_tile_regs_pkg::GW_TILE_REGS_DATA_WIDTH),
    .axi_lite_req_t (tile_cfg_axi_lite_32_req_t),
    .axi_lite_resp_t(tile_cfg_axi_lite_32_resp_t),
    .apb_req_t      (tile_cfg_apb_req_t),
    .apb_resp_t     (tile_cfg_apb_resp_t),
    .rule_t         (addr_rule_t)
  ) i_axi_lite_to_apb_tile_cfg (
    .clk_i          (clk_i),
    .rst_ni         (rst_ni),
    .axi_lite_req_i (tile_cfg_axi_lite_32_req),
    .axi_lite_resp_o(tile_cfg_axi_lite_32_rsp),
    .apb_req_o      (tile_cfg_apb_req),
    .apb_resp_i     (tile_cfg_apb_rsp),
    .addr_map_i     (TileApbAddrMap)
  );

  gw_tile_regs i_gw_tile_regs (
    .clk          (clk_i),
    .arst_n       (rst_ni),
    .s_apb_paddr  (tile_cfg_apb_req.paddr[gw_tile_regs_pkg::GW_TILE_REGS_MIN_ADDR_WIDTH-1:0]),
    .s_apb_penable(tile_cfg_apb_req.penable),
    .s_apb_psel   (tile_cfg_apb_req.psel),
    .s_apb_pwrite (tile_cfg_apb_req.pwrite),
    .s_apb_pprot  (tile_cfg_apb_req.pprot),
    .s_apb_pwdata (tile_cfg_apb_req.pwdata),
    .s_apb_pstrb  (tile_cfg_apb_req.pstrb),
    .s_apb_prdata (tile_cfg_apb_rsp.prdata),
    .s_apb_pready (tile_cfg_apb_rsp.pready),
    .s_apb_pslverr(tile_cfg_apb_rsp.pslverr),
    .hwif_out     (hwif_out)
  );

  //////////////////////////
  // Clock Gating & Reset //
  //////////////////////////

  tc_clk_gating i_tc_clk_gating_cluster (
    .clk_i,
    .en_i     (hwif_out.clk.en.value),
    .test_en_i(clk_rst_bypass_i),
    .clk_o    (tile_clk)
  );

`ifdef TARGET_XILINX
  // Using clk cells makes Vivado flag the reset as a clock tree
  assign tile_rst_n = (clk_rst_bypass_i) ? rst_ni : tile_rst_ni;
`else
  tc_clk_mux2 i_tc_reset_mux (
    .clk0_i   (hwif_out.rst.n.value),
    .clk1_i   (rst_ni),
    .clk_sel_i(clk_rst_bypass_i),
    .clk_o    (tile_rst_n)
  );
`endif



endmodule
