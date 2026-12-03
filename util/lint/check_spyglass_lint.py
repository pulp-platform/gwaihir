#!/usr/bin/env python3
# Copyright 2026 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
import argparse
import sys
from pathlib import Path
from pysynthutils import LintViolations


WAIVERS = [
    # unsigned argument passed to $unsigned system function
    'WRN_1024',
    # flop enable pin is constant
    'FlopEConst',
    # operand width mismatch across arithmetic/comparison operators
    'W116',
    # input declared but not read
    'W240',
    # instance output port left unconnected
    'W287b',
    # operand width mismatch across relational operators
    'W362',
    # signal assigned multiple times in the same always block
    'W415a',
    # based number literal contains don't-care (?), sim/synth mismatch risk
    'W467',
    # shift result wider than LHS truncates bits
    'W486',
    # variable assigned but never read
    'W528'
]

# Rule waivers scoped to a file or IP (bender checkout), rather than to the whole tile.
# `pattern` is a regex matched against the full source path; an entry of the form
# `/ip-[0-9a-f]+/` matches the `ip` checkout directory for any commit hash. An optional third
# regex must match the message, for a file that holds many modules (the H tile pickle).
TILE_FILE_WAIVERS = {
    'cheshire_tile': [
        # axi_in_req[6] is unconnected in this configuration: read but never set
        ('W123', r'cheshire_soc\.sv'),
        # axi_in_req[6] and reg_out_rsp[13] are unconnected in this configuration
        ('W287a', r'cheshire_soc\.sv'),
        # divsqrt handshake unset in scalar path (false positive)
        ('W123', r'fpnew\.pickle\.sv'),

        # initial assignment at declaration is ignored by synthesis
        ('SYNTH_89', r'/cva6-[0-9a-f]+/'),
        # hanging user instance removed during optimization (unused in this config)
        ('SYNTH_5032', r'/cheshire-[0-9a-f]+/'),
        # unreachable branch (dead case label)
        ('SYNTH_5037', r'/riscv-iommu-[0-9a-f]+/'),
        # assert statements are not synthesizable and are ignored
        ('SYNTH_5064', r'/cva6-[0-9a-f]+/'),
        ('SYNTH_5064', r'/tagger-[0-9a-f]+/'),
        # initial block is ignored for synthesis
        ('SYNTH_5143', r'/cva6-[0-9a-f]+/'),
        # unique if/case conditions are not all covered
        ('SYNTH_12605', r'/cva6-[0-9a-f]+/'),
        # property blocks are ignored for synthesis
        ('SYNTH_12611', r'/cva6-[0-9a-f]+/'),
        # asynchronous reset signal used as non-reset
        ('STARC05-1.3.1.3', r'/cva6-[0-9a-f]+/'),
        # clock signal used as a non-clock
        ('STARC05-1.4.3.4', r'/tech_cells_generic-[0-9a-f]+/'),
        # bit-width mismatch between function call argument and function input
        ('STARC05-2.1.3.1', r'/axi-[0-9a-f]+/'),
        ('STARC05-2.1.3.1', r'/axi_llc-[0-9a-f]+/'),
        ('STARC05-2.1.3.1', r'/cheshire-[0-9a-f]+/'),
        ('STARC05-2.1.3.1', r'/cva6-[0-9a-f]+/'),
        ('STARC05-2.1.3.1', r'cheshire_tile\.sv'),
        # logical operator used where a bit-wise operator is intended
        ('STARC05-2.1.4.5', r'/axi_llc-[0-9a-f]+/'),
        ('STARC05-2.1.4.5', r'/axi_riscv_atomics-[0-9a-f]+/'),
        ('STARC05-2.1.4.5', r'/cva6-[0-9a-f]+/'),
        # conditional expression does not evaluate to a scalar
        ('STARC05-2.1.5.3', r'/axi_llc-[0-9a-f]+/'),
        ('STARC05-2.1.5.3', r'/axi_riscv_atomics-[0-9a-f]+/'),
        ('STARC05-2.1.5.3', r'/cva6-[0-9a-f]+/'),
        # logical negation used on a vector
        ('STARC05-2.10.2.3', r'/axi_llc-[0-9a-f]+/'),
        ('STARC05-2.10.2.3', r'/cva6-[0-9a-f]+/'),
        # operand bit-width mismatch for logical operator
        ('STARC05-2.10.3.2a', r'/axi_riscv_atomics-[0-9a-f]+/'),
        ('STARC05-2.10.3.2a', r'/cva6-[0-9a-f]+/'),
        # flipflop assigned over the same signal
        ('STARC05-2.2.3.3', r'/cva6-[0-9a-f]+/'),
        # multi-bit expression where a one-bit expression is expected
        ('W224', r'/axi_llc-[0-9a-f]+/'),
        ('W224', r'/axi_riscv_atomics-[0-9a-f]+/'),
        ('W224', r'/cva6-[0-9a-f]+/'),
        # case label width does not match selector width
        ('W263', r'/clic-[0-9a-f]+/'),
        ('W263', r'/riscv-iommu-[0-9a-f]+/'),
        # bit select on an integer variable
        ('W215', r'/cva6-[0-9a-f]+/'),
        ('W215', r'/riscv-iommu-[0-9a-f]+/'),
        # loop index is not of type integer
        ('W480', r'/cva6-[0-9a-f]+/'),
        # parameter width does not match the assigned value
        ('ParamWidthMismatch-ML', r'/clic-[0-9a-f]+/'),
        ('ParamWidthMismatch-ML', r'/cva6-[0-9a-f]+/'),
        # parentheses around a reduction operator
        ('WRN_61', r'/cva6-[0-9a-f]+/'),
        # function sets a module-level variable (next-state convention)
        ('W424', r'/axi_llc-[0-9a-f]+/'),
        # design unit has an empty definition
        ('WarnAnalyzeBBox', r'/common_cells-[0-9a-f]+/'),
        # possibly unsynthesizable loop in a function
        ('W481a', r'/opentitan_peripherals-[0-9a-f]+/'),
        # blocking assignment in a clock-generation flip-flop (intentional)
        ('W336', r'/serial_link-[0-9a-f]+/'),
    ],
    'cluster_tile': [
        # initial assignment at declaration is ignored by synthesis
        ('SYNTH_89', r'/spatz_vpu-[0-9a-f]+/'),
        # unique if/case conditions are not all covered
        ('SYNTH_12605', r'/spatz_vpu-[0-9a-f]+/'),
        # ASSERT statements are not synthesizable
        # PACE assertion in FPnew, not intended to be synthesis
        ('SYNTH_5064', r'/fpnew-[0-9a-f]+/'),
        # vector `result_valid` used as a ternary condition in the reductions (implicit OR)
        ('W224', r'spatz_vfu\.sv'),
        ('STARC05-2.1.5.3', r'spatz_vfu\.sv'),
        # don't-care default `rdata_o = 'x` of the VRF read mux, only read when `rvalid_o` is set
        ('NoAssignX-ML', r'spatz_vrf\.sv'),
        # datamover_top gives hwpe_ctrl_slave 8 cores, which index past the 4-bit cfg.id
        ('SYNTH_5255', r'/hwpe-ctrl-[0-9a-f]+/rtl/deprecated/hwpe_ctrl_slave\.sv'),
        # the SYNTH_5255 above leaves hwpe_ctrl_slave unsynthesized
        ('ErrorAnalyzeBBox', r'/datamover-[0-9a-f]+/rtl/datamover_top\.sv'),
        # reversed interface array slice into the symmetric load/store mux
        ('W156', r'/datamover-[0-9a-f]+/rtl/datamover_streamer\.sv'),
        # === in a localparam
        ('W339a', r'/datamover-[0-9a-f]+/rtl/datamover_top\.sv'),

    ],

    'mem_tile_large': [
        # bit-width mismatch between function call argument and function input
        ('STARC05-2.1.3.1',   r'/cva6-[0-9a-f]+/'),
        # logical operator used where a bit-wise operator is intended
        ('STARC05-2.1.4.5',   r'/axi_riscv_atomics-[0-9a-f]+/'),
        # conditional expression does not evaluate to a scalar
        ('STARC05-2.1.5.3',   r'/axi_riscv_atomics-[0-9a-f]+/'),
        # operand bit-width mismatch for logical operator
        ('STARC05-2.10.3.2a', r'/axi_riscv_atomics-[0-9a-f]+/'),
        # multi-bit expression where a one-bit expression is expected
        ('W224',              r'/axi_riscv_atomics-[0-9a-f]+/'),
        # clock signal used as a non-clock
        ('STARC05-1.4.3.4',   r'/tech_cells_generic-[0-9a-f]+/'),
    ],

    'mem_tile_small': [
        # bit-width mismatch between function call argument and function input
        ('STARC05-2.1.3.1',   r'/cva6-[0-9a-f]+/'),
        # logical operator used where a bit-wise operator is intended
        ('STARC05-2.1.4.5',   r'/axi_riscv_atomics-[0-9a-f]+/'),
        # conditional expression does not evaluate to a scalar
        ('STARC05-2.1.5.3',   r'/axi_riscv_atomics-[0-9a-f]+/'),
        # operand bit-width mismatch for logical operator
        ('STARC05-2.10.3.2a', r'/axi_riscv_atomics-[0-9a-f]+/'),
        # multi-bit expression where a one-bit expression is expected
        ('W224',              r'/axi_riscv_atomics-[0-9a-f]+/'),
        # clock signal used as a non-clock
        ('STARC05-1.4.3.4',   r'/tech_cells_generic-[0-9a-f]+/'),
    ],

    # The pickle repeats findings that are waived for its source files elsewhere. The message
    # names the `_htile` module where Spyglass gives one.
    'h_tile': [
        ('SYNTH_12604', r'h_tile_pickle\.sv', r'^WORK_snitch_htile_'),
        ('W123', r'h_tile_pickle\.sv', r"^Variable 'decoder_req_i\..*@spatz_decoder_htile'\]$"),
        ('W123', r'h_tile_pickle\.sv', r"^Variable 'issue_req_i\..*@spatz_fpu_sequencer_htile'\]$"),
        ('W123', r'h_tile_pickle\.sv', r"^Variable 'sb_id_i'.*@spatz_controller_htile'\]$"),
        ('SYNTH_12605', r'h_tile_pickle\.sv', r'^spatz_vfu_htile '),
        ('SYNTH_5064', r'h_tile_pickle\.sv', r'^WORK_fpnew_pace_fma_multi_htile_'),
        # Spatz; the message has no module name
        ('SYNTH_89', r'h_tile_pickle\.sv'),
        ('NoAssignX-ML', r'h_tile_pickle\.sv', r"Initialization to 'x'"),
        # the deprecated common_cells wrappers
        ('SYNTH_5143', r'h_tile_pickle\.sv', r'^(WORK_)?(fifo_v3|lzc|addr_decode|stream_register)_htile'),
        # the aligner of the 1088-bit Surya port has a mux with a 2048-bit input, above the limit
        ('FLAT_504', r'h_tile_pickle\.sv', r"module 'WORK_konark_tcdm_aligner_htile_"),
    ],

    'ucie_tile': [
        # blocking assignment in the T-flip-flops of the APB clock divider (intentional)
        ('W336', r'/common_cells-[0-9a-f]+/src/cc_clk_int_div\.sv'),
    ],
}





TILES_DIR = Path(__file__).parent / 'build'
TOP = 'gwaihir_top'

IMPLICIT_MACROS = [
    'TARGET_FLIST',
    'TARGET_RTL',
    'TARGET_CVA6',
    'TARGET_CV64A6_GWAIHIR',
    'TARGET_GW_GEN_RTL',
    'TARGET_MXCORE_HWPE',
    'TARGET_TECH_CELLS_GENERIC_INCLUDE_TC_SYNC',
    'TARGET_SPATZ_PACE',
    # passed to the dependencies by the `pass_targets` of snitch_cluster
    'TARGET_SNITCH_CLUSTER',
    # FPnew format defines exported by the MXCore Bender.yml (`defines`), passed to the whole design
    'EN_FP8',
    'EN_FP8ALT',
    'EN_FP6',
    'EN_FP6ALT',
    'EN_FP4',
]


def tile_files(tile, tiles_dir):
    """Return the set of source files reachable from the `tile` top module.

    The file lists are generated by `bender script flist-plus --top <tile>`
    (generated by `make spyglass-<tile>`), so they follow the actual module hierarchy.
    A file shared by several tiles belongs to all of them. The pseudo-tile
    `gwaihir_top` selects the files only the top level needs.
    """
    def read(name):
        with open(tiles_dir / f'{name}.f') as f:
            return {str(Path(line.strip()).resolve()) for line in f
                    if line.strip() and not line.startswith('+')}

    if tile != TOP:
        return read(tile)
    others = set().union(*(read(f.stem) for f in tiles_dir.glob('*.f') if f.stem != TOP))
    return read(TOP) - others


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('report', help='Path to moresimple.rpt')
    parser.add_argument('--tile', help='Only report violations in files reachable from this tile '
                                       'top module (e.g. cluster_tile), or in files only the top '
                                       f'level needs ({TOP}). Default: report everything.')
    parser.add_argument('--tiles-dir', type=Path, default=TILES_DIR,
                        help='Directory with the per-tile file lists <tile>.f')
    args = parser.parse_args()

    # Parse report for violations
    df = LintViolations(args.report).df
    print(f'Read {len(df)} violations.')

    # Ignore all info messages (Severity == Info)
    df = df[df.severity != 'Info']
    print(f'Ignore info messages. {len(df)} messages remaining.')

    # Ignore overlapping conditions in decoder's unique case statement
    # (ignore SYNTH_12604 in snitch.sv and snitch_sequencer.sv)
    # TODO(colluca): do not ignore sequencer error
    df = df[~((df.rule == 'SYNTH_12604') &
              (df.file.str.contains(r'snitch(?:_sequencer)?\.sv')))]
    print(f'Ignore SYNTH_12604 in snitch and snitch_sequencer. {len(df)} messages remaining.')

    # Ignore "read but never set" on the fields of the decoder's request port
    # (ignore W123 on decoder_req_i in spatz_decoder.sv)
    # This is a fake error, which we have verified multiple times
    df = df[~((df.rule == 'W123') &
              (df.file.str.contains(r'spatz_decoder\.sv')) &
              (df.message.str.contains(r"Variable 'decoder_req_i\.")))]
    print(f'Ignore W123 on decoder_req_i in spatz_decoder. {len(df)} messages remaining.')

    # Ignore "read but never set" on the reorder buffer IDs in the VLSU
    # (ignore W123 on sb_id_i in spatz_controller.sv)
    # This is a fake error, the field is not in use without out-of-order read.
    df = df[~((df.rule == 'W123') &
              (df.file.str.contains(r'spatz_controller\.sv')) &
              (df.message.str.contains(r"Variable 'sb_id_i'")))]
    print(f'Ignore W123 on sb_id_i in spatz_controller. {len(df)} messages remaining.')

    # Ignore "read but never set" on the fields of the fpu_sequencer
    # (ignore W123 on issue_req_i in spatz_fpu_sequencer.sv)
    # This is a fake error, which we have verified multiple times
    df = df[~((df.rule == 'W123') &
              (df.file.str.contains(r'spatz_fpu_sequencer\.sv')) &
              (df.message.str.contains(r"Variable 'issue_req_i\.")))]
    print(f'Ignore W123 on issue_req_i in spatz_fpu_sequencer. {len(df)} messages remaining.')

    # Ignore "read but never set" on the fields of the fpu_sequencer
    # (ignore W123 on issue_req_i in spatz_fpu_sequencer.sv)
    # This is a fake error, which we have verified multiple times
    df = df[~((df.rule == 'W123') &
              (df.file.str.contains(r'spatz_fpu_sequencer\.sv')) &
              (df.message.str.contains(r"Variable 'issue_req_i\.")))]
    print(f'Ignore W123 on issue_req_i in spatz_fpu_sequencer. {len(df)} messages remaining.')

    # Ignore the W123 summary row pointing to SignalUsageReport.rpt. It is not a finding: Spyglass
    # adds it whenever any W123 exists, waived or not and it then results as an error.
    df = df[~((df.rule == 'W123') &
              (df.file.str.contains(r'SignalUsageReport\.rpt')))]
    print(f'Ignore the W123 pointer to SignalUsageReport.rpt. {len(df)} messages remaining.')

    # Ignore the width mismatch between the case labels and the selector in the FlooNoC reduction
    # arbiter. The labels are the (narrower) reserved opcodes: SystemVerilog zero-extends them to
    # the selector width, so the comparison is correct.
    df = df[~((df.rule == 'W263') &
              (df.file.str.contains(r'floo_reduction_arbiter\.sv')))]
    print(f'Ignore W263 in floo_reduction_arbiter. {len(df)} messages remaining.')

    # Ignore the width and enum type findings in the NoC reduction -> DCA decoder. Its enums use the
    # default 32-bit base type and are compared with, or assigned from, the narrower fields of
    # `dca_op_t`. SystemVerilog zero-extends them, so the decoding is correct.
    DCA_RULES = ['W263', 'STARC05-2.1.3.1', 'WRN_1459']
    df = df[~(df.rule.isin(DCA_RULES) & df.file.str.contains(r'floo_dca_decode\.sv'))]
    print(f'Ignore {", ".join(DCA_RULES)} in floo_dca_decode. {len(df)} messages remaining.')

    # Ignore the out-of-range bit-selects in CVA6 branches that this configuration disables: the
    # CSRs of TLB lock entries 9-16 (8 lockable ways) and the AES operands of the second issue port
    # (single issue). Both are guarded by configuration parameters and never evaluated.
    tlb_lock = (df.file.str.contains(r'/cva6-[0-9a-f]+/core/csr_regfile\.sv') &
                df.message.str.contains(r'Bit-select \( tlb_lock_(?:pte|vpn|id)_[qd]'
                                        r'\[(?:[89]|1[0-5])\] \)'))
    issue_port = (df.file.str.contains(r'/cva6-[0-9a-f]+/core/issue_read_operands\.sv') &
                  df.message.str.contains(r'Bit-select \( (?:aes_valid_n|orig_instr_i)\[1\]'))
    df = df[~((df.rule == 'WRN_27') & (tlb_lock | issue_port))]
    print(f'Ignore WRN_27 on the disabled TLB lock entries and issue port of CVA6. '
          f'{len(df)} messages remaining.')

    # Ignore everything in the deprecated common_cells wrappers (src/deprecated/*). They are thin
    # compatibility shims for the old module names and are not used by FlooNoC.
    df = df[~df.file.str.contains(r'common_cells[^/]*/src/deprecated/')]
    print(f'Ignore common_cells/src/deprecated. {len(df)} messages remaining.')

    # In hwpe-ctrl/rtl/deprecated/hwpe_ctrl_regfile.sv:314, the int unsigned EXT_IN_REGGED parameter
    # is passed as ~EXT_IN_REGGED to an if() condition: A logical NOT (!) is expected instead of bitwise
    # NOT (~). This anyway, is harmless for MXCore and can be waived rather than fixing it upstream,
    # since hwpe-ctrl is used outside MXCore too.
    df = df[~((df.rule == 'W224') &
              (df.message.str.contains('EXT_IN_REGGED')))]
    print(f'Ignore W224 for EXT_IN_REGGED in hwpe-ctrl. {len(df)} messages remaining.')

    # In hwpe-ctrl/rtl/deprecated/hwpe_ctrl_slave.sv:266, ignore the undriven regfile_flags.is_working
    # signal. This is a dead field and genuinely unused, never assigned and never read.
    df = df[~((df.rule == 'W287a') &
              (df.file.str.contains(r'hwpe_ctrl_slave\.sv')) &
              (df.message.str.contains('is_working')))]
    print(f'Ignore W287a for regfile_flags.is_working in hwpe_ctrl_slave. {len(df)} messages remaining.')

    # In hwpe-ctrl/rtl/deprecated/hwpe_ctrl_slave.sv, the running_state and context_state FSMs
    # describe the next-state logic and the state flip-flop in the same always block. This is a
    # coding-style rule, not a functional problem, in a deprecated file used by MXCore.
    df = df[~((df.rule == 'STARC05-2.11.3.1') &
              (df.file.str.contains(r'hwpe_ctrl_slave\.sv')) &
              (df.message.str.contains(r'hwpe_ctrl_slave\.(?:running|context)_state')))]
    print(f'Ignore STARC05-2.11.3.1 for the FSMs of hwpe_ctrl_slave. {len(df)} messages remaining.')

    # In redundancy_cells/rtl/hsiao_ecc/hsiao_ecc_pkg.sv:64, `!needed` is used on an int unsigned
    # loop counter of an elaboration-time function (ideal_fanin), i.e. `needed == 0`. Harmless.
    # Waived here and not per tile: the package is analyzed but is in no tile file list.
    df = df[~((df.rule == 'STARC05-2.10.2.3') &
              (df.file.str.contains(r'hsiao_ecc_pkg\.sv')) &
              (df.message.str.contains(r'\(!needed\)')))]
    print(f'Ignore STARC05-2.10.2.3 for !needed in hsiao_ecc_pkg. {len(df)} messages remaining.')

    # Waive unused macro warnings for macros created implicitly by bender
    df = df[~((df.rule == 'CMD_define02') &
              (df.message.str.contains('|'.join(IMPLICIT_MACROS))))]
    print(f'Waive CMD_define02 for {", ".join(IMPLICIT_MACROS)}. {len(df)} messages remaining.')

    # Waive safe to ignore rules
    df = df[~df.rule.isin(WAIVERS)]
    print(f'Waive {", ".join(WAIVERS)}. {len(df)} messages remaining.')

    # Restrict to the files owned by the requested tile
    if args.tile:
        files = tile_files(args.tile, args.tiles_dir)
        # astype(bool): on an empty frame the mask is an object Series, which pandas would take as
        # a column selection (dropping all columns) instead of a row filter
        df = df[df.file.map(lambda f: str(Path(f).resolve()) in files).astype(bool)]
        print(f'Keep only violations in tile {args.tile}. {len(df)} messages remaining.')

    # Apply the file-scoped waivers reviewed for each tile, only to the files of that tile.
    # Without --tile, the waivers of all tiles apply.
    for tile in [args.tile] if args.tile else TILE_FILE_WAIVERS:
        files = tile_files(tile, args.tiles_dir)
        in_tile = df.file.map(lambda f: str(Path(f).resolve()) in files).astype(bool)
        for rule, pattern, *message in TILE_FILE_WAIVERS.get(tile, []):
            hit = in_tile.reindex(df.index) & (df.rule == rule) & df.file.str.contains(pattern)
            if message:
                hit &= df.message.str.contains(message[0])
            df = df[~hit]
        print(f'Apply file waivers of tile {tile}. {len(df)} messages remaining.')

    # Fail on remaining messages
    if len(df) > 0:
        print(f'FAIL: {len(df)} violation(s) found')
        # Print remaining messages
        for _, v in df.iterrows():
            print(f'  [{v.severity}] {v.rule}  {v.file}:{v.line}  {v.message}')
        sys.exit(1)
    print('PASS')


if __name__ == '__main__':
    main()
