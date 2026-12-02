# Copyright 2025 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Author: Lorenzo Leone <lleone@iis.ee.ethz.ch>
# Author: Tim Fischer <fischeti@iis.ee.ethz.ch>

GW_ROOT ?= $(shell pwd -P)
GW_GEN_DIR = $(GW_ROOT)/.generated
GW_GEN_HW_DIR = $(GW_GEN_DIR)/hw
GW_GEN_SW_DIR = $(GW_GEN_DIR)/sw
BENDER_ROOT ?= $(GW_ROOT)/.bender

# Executables — must be defined before dependency paths that call $(BENDER)
BENDER           ?= bender --suppress W22 -d $(GW_ROOT)
FLOO_GEN         ?= floogen
VERIBLE_FMT      ?= verible-verilog-format
VERIBLE_FMT_ARGS ?= --flagfile .verilog_format --inplace --verbose
PEAKRDL          ?= peakrdl
MAKO_RENDER      ?= mako-render
SG_SHELL         ?= sg_shell
MORTY            ?= morty

# Configuration files
FLOO_CFG   ?= $(GW_ROOT)/cfg/gwaihir_noc.yml
SN_CFG     ?= $(GW_GEN_DIR)/snitch_cluster.json
SN_CFG_TPL ?= $(GW_ROOT)/cfg/snitch_cluster.json.mako
PLIC_CFG   ?= $(GW_ROOT)/cfg/rv_plic.cfg.hjson

# Query a value at path $(1) from the FlooNoC config
floo_query = $(shell $(FLOO_GEN) query -c $(FLOO_CFG) $(FLOO_PARAMS) "$(1)" 2>/dev/null)

# L2 SPM base address, queried from the FlooNoC config so it stays in sync with FLOO_CFG
L2_START_ADDR ?= $(shell $(FLOO_GEN) query -c $(FLOO_CFG) $(FLOO_PARAMS) "endpoints.l2_spm_0.addr_range[0].start" 2>/dev/null | xargs printf '0x%x\n')

# Root directories of dependencies
CHS_ROOT  = $(shell $(BENDER) path cheshire)
SN_ROOT   = $(shell $(BENDER) path snitch_cluster)
FLOO_ROOT = $(shell $(BENDER) path floo_noc)

# Bender prerequisites
BENDER_YML = $(GW_ROOT)/Bender.yml
BENDER_LOCK = $(GW_ROOT)/Bender.lock

################
# Bender flags #
################

COMMON_TARGS += -t rtl -t cva6 -t cv64a6_gwaihir -t gw_gen_rtl -t tech_cells_generic_include_tc_sync -t mxcore_hwpe
SIM_TARGS += -t simulation -t test -t idma_test

COMMON_DEFINES += $(SN_COMMON_BENDER_FLAGS)
COMMON_TARGS += $(COMMON_DEFINES)

############
# Cheshire #
############

CLINTCORES ?= 17
AXIRT_NUM_MGRS ?= 7
SLINK_NUM_LANES ?= 8
FLOO_PARAMS += -P csh_slink_num_lanes=$(SLINK_NUM_LANES)
include $(CHS_ROOT)/cheshire.mk

.PHONY: $(OTPROOT)/.generated2
$(CHS_ROOT)/hw/rv_plic.cfg.hjson: $(OTPROOT)/.generated2
$(OTPROOT)/.generated2: $(PLIC_CFG)
	@flock -x $@ sh -c ' \
	  cmp -s $(PLIC_CFG) $(CHS_ROOT)/hw/rv_plic.cfg.hjson || cp $(PLIC_CFG) $(CHS_ROOT)/hw/rv_plic.cfg.hjson; \
	  touch $@'

#############
# systemRDL #
#############
DOCS_DIR         ?= $(GW_ROOT)/docs
DOCS_ADDRMAP_MD  ?= $(DOCS_DIR)/addressmap.md
DOCS_SITE_DIR    ?= $(GW_GEN_DIR)/docs-site

UCIE_SLINK_NUM_LANES ?= 256
UCIE_SLINK_EN_DDR    ?= 0

HTILE_CLUSTER_RDL = $(GW_GEN_HW_DIR)/htile.rdl
UCIE_SLINK_RDL = $(SLINK_ROOT)/src/regs/slink_reg.rdl

$(GW_GEN_DIR) $(GW_GEN_SW_DIR):
	@mkdir -p $@

GW_RDL_ALL += $(GW_GEN_HW_DIR)/fll.rdl $(GW_GEN_HW_DIR)/pll.rdl $(GW_GEN_HW_DIR)/gw_chip_regs.rdl
GW_RDL_ALL += $(GW_GEN_HW_DIR)/lpddr.rdl
GW_RDL_ALL += $(GW_GEN_HW_DIR)/snitch_cluster.rdl
GW_RDL_ALL += $(HTILE_CLUSTER_RDL)
GW_RDL_ALL += $(UCIE_SLINK_RDL)
GW_RDL_ALL += $(wildcard $(GW_ROOT)/cfg/rdl/*.rdl)

GW_RDL_CHS_ADDR = $(GW_GEN_DIR)/gwaihir_addrmap_64b.rdl
GW_RDL_SN_ADDR = $(GW_GEN_DIR)/gwaihir_addrmap_32b.rdl

PEAKRDL_INCLUDES += -I $(GW_ROOT)/cfg/rdl
PEAKRDL_INCLUDES += -I $(SN_ROOT)/hw/snitch_cluster/src/snitch_cluster_peripheral
PEAKRDL_INCLUDES += -I $(CHS_ROOT)/hw
PEAKRDL_INCLUDES += -I $(dir $(UCIE_SLINK_RDL))
PEAKRDL_INCLUDES += $(CHS_PEAKRDL_INCLUDES)

PEAKRDL_INCLUDES += -I $(GW_GEN_HW_DIR)

$(GW_GEN_HW_DIR)/gw_tile_regs.sv: $(GW_GEN_HW_DIR)/gw_tile_regs_pkg.sv
$(GW_GEN_HW_DIR)/gw_tile_regs_pkg.sv: $(GW_ROOT)/cfg/rdl/gw_tile_regs.rdl
	$(PEAKRDL) regblock $< -o $(GW_GEN_HW_DIR) --cpuif apb4-flat --default-reset arst_n

$(GW_GEN_HW_DIR)/gw_ucie_tile_regs.sv: $(GW_GEN_HW_DIR)/gw_ucie_tile_regs_pkg.sv
$(GW_GEN_HW_DIR)/gw_ucie_tile_regs_pkg.sv: $(GW_ROOT)/cfg/rdl/gw_ucie_tile_regs.rdl
	$(PEAKRDL) regblock $< -o $(GW_GEN_HW_DIR) --cpuif apb4-flat --default-reset arst_n

# UCIe SLink registers
$(GW_GEN_HW_DIR)/ucie_slink_reg.sv: $(GW_GEN_HW_DIR)/ucie_slink_reg_pkg.sv
$(GW_GEN_HW_DIR)/ucie_slink_reg_pkg.sv: $(UCIE_SLINK_RDL)
	$(PEAKRDL) regblock $< -o $(GW_GEN_HW_DIR) --cpuif apb4-flat --default-reset arst_n --module-name ucie_slink_reg \
		--package-name ucie_slink_reg_pkg  -P NumLanes=$(UCIE_SLINK_NUM_LANES) -P EnDdr=$(UCIE_SLINK_EN_DDR)

$(GW_RDL_CHS_ADDR) $(GW_RDL_SN_ADDR): $(FLOO_CFG)
	$(FLOO_GEN) rdl -c $(FLOO_CFG) $(FLOO_PARAMS) -o $(GW_GEN_DIR) --as-mem --memwidth=32

$(GW_GEN_HW_DIR)/fll.rdl $(GW_GEN_HW_DIR)/pll.rdl $(GW_GEN_HW_DIR)/gw_chip_regs.rdl $(GW_GEN_HW_DIR)/lpddr.rdl: | $(GW_GEN_HW_DIR)
	@touch $@

$(GW_GEN_HW_DIR)/gw_addrmap_pkg.sv: $(GW_RDL_CHS_ADDR) $(GW_RDL_ALL) | $(GW_GEN_HW_DIR)
	$(PEAKRDL) raw-header $< -o $@ $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) --format svpkg --no-prefix

# Cheshire
$(GW_GEN_SW_DIR)/gw_addrmap_64b.h: $(GW_RDL_CHS_ADDR) $(GW_RDL_ALL) | $(GW_GEN_SW_DIR)
	$(PEAKRDL) c-header $< $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) -o $@ -i -b ltoh

$(GW_GEN_HW_DIR)/gw_addrmap_64b.svh: $(GW_RDL_CHS_ADDR) $(GW_RDL_ALL) | $(GW_GEN_HW_DIR)
	$(PEAKRDL) raw-header $< -o $@ $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) --format svh --no-prefix

$(GW_GEN_SW_DIR)/gw_raw_addrmap_64b.h: $(GW_RDL_CHS_ADDR) $(GW_RDL_ALL) | $(GW_GEN_SW_DIR)
	$(PEAKRDL) raw-header $< -o $@ $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) --format c --base-name gw

# Snitch
$(GW_GEN_SW_DIR)/gw_addrmap_32b.h: $(GW_RDL_SN_ADDR) $(GW_RDL_ALL) | $(GW_GEN_SW_DIR)
	$(PEAKRDL) c-header $< $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) -o $@ -i -b ltoh

$(GW_GEN_SW_DIR)/gw_raw_addrmap_32b.h: $(GW_RDL_SN_ADDR) $(GW_RDL_ALL) | $(GW_GEN_SW_DIR)
	$(PEAKRDL) raw-header $< -o $@ $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) --format c --base-name gw

GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_tile_regs.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_tile_regs_pkg.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_ucie_tile_regs.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_ucie_tile_regs_pkg.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_addrmap_64b.svh
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/gw_addrmap_pkg.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/ucie_slink_reg_pkg.sv
GW_RDL_HW_ALL += $(GW_GEN_HW_DIR)/ucie_slink_reg.sv

.PHONY: docs docs-build docs-serve docs-clean rdl-markdown

docs rdl-markdown: $(DOCS_ADDRMAP_MD)
$(DOCS_ADDRMAP_MD): $(GW_RDL_CHS_ADDR) $(GW_RDL_ALL) | $(DOCS_DIR)
	$(PEAKRDL) markdown $< $(PEAKRDL_INCLUDES) $(PEAKRDL_DEFINES) -o $@

$(DOCS_DIR):
	mkdir -p $@

docs-build: $(DOCS_ADDRMAP_MD)
	$(UV) run --group docs zensical build --clean

docs-serve: $(DOCS_ADDRMAP_MD)
	$(UV) run --group docs zensical serve --open

docs-clean:
	rm -rf $(DOCS_ADDRMAP_MD) $(GW_GEN_DIR)/docs-site

##################
# Snitch Cluster #
##################

SN_GEN_DIR = $(GW_GEN_HW_DIR)
# Must match `double_bw` and `xpace` in cfg/snitch_cluster.json.mako
SN_SPATZ_DOUBLE_BW ?= ON
SN_SPATZ_PACE      ?= ON
include $(SN_ROOT)/make/common.mk
include $(SN_ROOT)/make/toolchain.mk
include $(SN_ROOT)/make/rtl.mk

# Render the cluster configuration named $(1) to $@
sn_cfg_render = $(MAKO_RENDER) --var name=$(1) --var nr_clusters=$(call floo_query,endpoints.cluster.num) \
	--var collective_width=$(call floo_query,protocols.wide_in.user_width.collective_op) \
	--output-file $@ $(SN_CFG_TPL)

$(SN_CFG): $(SN_CFG_TPL) $(FLOO_CFG) | $(GW_GEN_DIR)
	$(call sn_cfg_render,snitch_cluster)

.PHONY: sn-hw-clean sn-hw-all

sn-hw-all: $(SN_CFG) $(SN_CLUSTER_WRAPPER_PKG) $(SN_SPATZ_PKG)
sn-hw-clean:
	rm -rf $(SN_CLUSTER_WRAPPER_PKG) $(SN_SPATZ_PKG) $(SN_SPATZ_CFG)
	rm -f $(SN_CFG)

##########
# H-tile #
##########

HTILE_CFG ?= $(GW_GEN_DIR)/htile_cluster.json

$(HTILE_CFG): $(SN_CFG_TPL) $(FLOO_CFG) | $(GW_GEN_DIR)
	$(call sn_cfg_render,htile)

$(HTILE_CLUSTER_RDL): $(HTILE_CFG) $(SN_CLUSTER_GEN) $(SN_CLUSTER_GEN_SRC) $(SN_CLUSTER_RDL_TPL) | $(GW_GEN_HW_DIR)
	$(SN_CLUSTER_GEN) -c $< -o $@ --template $(SN_CLUSTER_RDL_TPL)

.PHONY: htile-hw-clean htile-hw-all

htile-hw-all: $(HTILE_CLUSTER_RDL)
htile-hw-clean:
	rm -f $(HTILE_CFG) $(HTILE_CLUSTER_RDL)

# The H tile RTL is a morty pickle of `h_tile` at HTILE_SRC_REV.
HTILE_SRC_REV ?= 04c0188d8b9e5510fde386606aa85c35fef994cc
HTILE_SRC_DIR ?= $(GW_GEN_DIR)/htile_src
HTILE_PICKLE   = $(GW_ROOT)/hw/htile/h_tile_pickle.sv
HTILE_BENDER   = bender --suppress W22 -d $(HTILE_SRC_DIR)

# The file list drops the shared files and the overridden Snitch wrapper package, and adds back the
# double-bandwidth VLSU like the lint file lists. Defines propagate across files as in one vlog call,
# so the include guards keep file-level typedefs unique. SYNTHESIS drops only assertions, tracers
# and debug signals. The sed adds the line continuation that snitch/typedef.svh misses: without it,
# instr_rsp_t sits at file scope and clashes with the cluster tiles' copy in Spyglass. The pickle
# leaves out axi_mcast_xbar_unmuxed_intf, which the axi sources hide from VCS.
.PHONY: htile-pickle
htile-pickle:
	rm -rf $(HTILE_SRC_DIR) && mkdir -p $(HTILE_SRC_DIR)/.bender/git
	git -C $(GW_ROOT) archive $(HTILE_SRC_REV) | tar -x -C $(HTILE_SRC_DIR)
	ln -s $(BENDER_ROOT)/git/db $(HTILE_SRC_DIR)/.bender/git/db
	$(HTILE_BENDER) checkout
	$(MAKE) -C $(HTILE_SRC_DIR) gwaihir-hw-all CHS_MODELS_ALL=
	sed -i 's/^\(  typedef `SNITCH_INSTR_REQ_STRUCT(__addr_width) instr_req_t;\)$$/\1 \\/' \
		$$($(HTILE_BENDER) path snitch_cluster)/hw/snitch/include/snitch/typedef.svh
	$(HTILE_BENDER) script flist-plus $(LINT_TARGS) --suppress E31 \
		--top h_tile --broken keep | sed -e '/\/tech_cells_generic-/d' -e '/\/floo_gwaihir_noc_pkg\.sv$$/d' \
		-e '/\/hw\/generated\/snitch_cluster_wrapper_pkg\.sv$$/d' -e '/^$$/d' \
		-e 's|^\(.*/\)spatz_vlsu\.sv$$|&\n\1spatz_doublebw_vlsu.sv|' > $(HTILE_SRC_DIR)/h_tile.f
	$(MORTY) --propagate_defines --flist $(HTILE_SRC_DIR)/h_tile.f -s _htile -e h_tile \
		-e floo_pkg --exclude floo_pkg --exclude axi_mcast_xbar_unmuxed_intf -D SYNTHESIS -o $(HTILE_PICKLE)

###########
# FlooNoC #
###########

.PHONY: floo-hw-all floo-clean

# Check if `VERIBLE_FMT` executable is valid, otherwise don't format FlooGen output
FLOO_GEN_FLAGS = --no-format
ifeq ($(shell $(VERIBLE_FMT) --version >/dev/null 2>&1 && echo OK),OK)
	FLOO_GEN_FLAGS = --verible-fmt-bin="$(VERIBLE_FMT)" --verible-fmt-args="$(VERIBLE_FMT_ARGS)"
endif

floo-hw-all: $(GW_GEN_HW_DIR)/floo_gwaihir_noc_pkg.sv
$(GW_GEN_HW_DIR)/floo_gwaihir_noc_pkg.sv: $(FLOO_CFG)
	$(FLOO_GEN) pkg -c $(FLOO_CFG) $(FLOO_PARAMS) -o $(GW_GEN_HW_DIR) $(FLOO_GEN_FLAGS)


floo-clean:
	rm -f $(GW_GEN_HW_DIR)/floo_gwaihir_noc_pkg.sv
	rm -f $(GW_RDL_CHS_ADDR) $(GW_RDL_SN_ADDR)

###################
# Physical Design #
###################

PD_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/gwaihir-pd.git
PD_COMMIT ?= 5fa7ebcf305910793cdcf626c475be0e74947e66
PD_DIR = $(GW_ROOT)/pd

PCIE_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/pcie.git
PCIE_COMMIT ?= a0b0838eef8fedbd1f93b91f53a2c2c930a28e84
PCIE_DIR = $(GW_ROOT)/.deps/pcie

UCIE_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/ucie.git
UCIE_COMMIT ?= 193ac5eb387d667707a80d0aaf98d3f483a10535
UCIE_DIR = $(GW_ROOT)/.deps/ucie

LPDDR_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/lpddr.git
LPDDR_COMMIT ?= 043b8419c6e83ce2b6ed25ee106678f448147dd2
LPDDR_DIR = $(GW_ROOT)/.deps/lpddr

TUM_NPU_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/tum_npu.git
TUM_NPU_COMMIT ?= 0b3e5df7e21bcf7bfee162cd88c38ab09e30477d
TUM_NPU_DIR = $(GW_ROOT)/.deps/tum_npu

PLL_REMOTE ?= git@iis-git.ee.ethz.ch:gwaihir/pll.git
PLL_COMMIT ?= 3204a86a6f7b6675af9d67626ade1857c8913215
PLL_DIR = $(GW_ROOT)/.deps/pll

.PHONY: init-pd clean-pd update-pd-commit

init-pd: $(PD_DIR) $(PCIE_DIR) $(LPDDR_DIR) $(UCIE_DIR) $(TUM_NPU_DIR) $(PLL_DIR)
$(PD_DIR):
	git clone $(PD_REMOTE) $(PD_DIR)
	cd $(PD_DIR) && git checkout $(PD_COMMIT)

$(PCIE_DIR):
	git clone $(PCIE_REMOTE) $(PCIE_DIR)
	cd $(PCIE_DIR) && git checkout $(PCIE_COMMIT)
	cp $(PCIE_DIR)/sw/tests/*.c $(GW_ROOT)/sw/cheshire/tests/

$(UCIE_DIR):
	git clone $(UCIE_REMOTE) $(UCIE_DIR)
	cd $(UCIE_DIR) && git checkout $(UCIE_COMMIT)
	cp $(UCIE_DIR)/sw/tests/*.c $(GW_ROOT)/sw/cheshire/tests/

$(LPDDR_DIR):
	git clone $(LPDDR_REMOTE) $(LPDDR_DIR)
	cd $(LPDDR_DIR) && git checkout $(LPDDR_COMMIT)

$(TUM_NPU_DIR):
	git clone $(TUM_NPU_REMOTE) $(TUM_NPU_DIR)
	cd $(TUM_NPU_DIR) && git checkout $(TUM_NPU_COMMIT)

$(PLL_DIR):
	git clone $(PLL_REMOTE) $(PLL_DIR)
	cd $(PLL_DIR) && git checkout $(PLL_COMMIT)
	cp $(PLL_DIR)/sw/tests/*.c $(GW_ROOT)/sw/cheshire/tests/


update-pd-commit:
	sed -i 's/^PD_COMMIT ?= .*/PD_COMMIT ?= $(shell git -C $(PD_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))
	sed -i 's/^LPDDR_COMMIT ?= .*/LPDDR_COMMIT ?= $(shell git -C $(LPDDR_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))
	sed -i 's/^PCIE_COMMIT ?= .*/PCIE_COMMIT ?= $(shell git -C $(PCIE_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))
	sed -i 's/^UCIE_COMMIT ?= .*/UCIE_COMMIT ?= $(shell git -C $(UCIE_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))
	sed -i 's/^TUM_NPU_COMMIT ?= .*/TUM_NPU_COMMIT ?= $(shell git -C $(TUM_NPU_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))
	sed -i 's/^PLL_COMMIT ?= .*/PLL_COMMIT ?= $(shell git -C $(PLL_DIR) rev-parse HEAD)/' $(firstword $(MAKEFILE_LIST))

clean-pd:
	rm -f $(PCIE_SW_TESTS_VENDORED)
	rm -rf $(PD_DIR) $(PCIE_DIR) $(UCIE_DIR) $(LPDDR_DIR) $(TUM_NPU_DIR)

-include $(PD_DIR)/pd.mk
-include $(LPDDR_DIR)/lpddr.mk

# pd gives vopt access only to the unpickled fpnew_pace modules.
VOPT_ARGS_CHIP += +acc+fpnew_pace_fma_multi_htile+fpnew_pace_partition_htile


#########################
# General Phony targets #
#########################

GW_HW_ALL += $(CHS_HW_ALL)
GW_HW_ALL += $(CHS_MODELS_ALL)
GW_HW_ALL += $(GW_RDL_HW_ALL)

.PHONY: gwaihir-hw-all gwaihir-hw-clean clean

gwaihir-hw-all all: $(GW_HW_ALL) sn-hw-all htile-hw-all floo-hw-all

gwaihir-hw-clean: sn-hw-clean htile-hw-clean floo-clean
	rm -rf $(GW_HW_ALL)
	rm -rf $(GW_GEN_HW_DIR)

clean: gwaihir-hw-clean docs-clean
	rm -rf $(BENDER_ROOT)

############
# Software #
############

include $(GW_ROOT)/sw/sw.mk

#################
# Spyglass lint #
#################

LINT_DIR       = $(GW_ROOT)/util/lint
LINT_BUILD_DIR = $(LINT_DIR)/build
LINT_TOP      ?= gwaihir_top
LINT_REPORT    = $(LINT_BUILD_DIR)/$(LINT_TOP)/consolidated_reports/$(LINT_TOP)_lint_lint_rtl/moresimple.rpt
LINT_LOG       = $(LINT_BUILD_DIR)/spyglass.log
# Generated RTL is only required to exist (order-only), since some of it is regenerated on every
# make invocation and would otherwise trigger a spurious re-run of Spyglass
LINT_TILES    ?= gwaihir_top cheshire_tile cluster_tile mem_tile_small mem_tile_large ucie_tile pcie_tile dummy_tile h_tile
LINT_GEN_RTL   = $(GW_HW_ALL) $(SN_CLUSTER_WRAPPER_PKG) $(SN_SPATZ_PKG) $(GW_GEN_HW_DIR)/floo_gwaihir_noc_pkg.sv
LINT_TARGS    ?= $(COMMON_TARGS) -t synthesis

.PHONY: spyglass $(addprefix spyglass-,$(LINT_TILES)) spyglass-clean

$(LINT_BUILD_DIR):
	mkdir -p $@

$(LINT_BUILD_DIR)/analyze.tcl: $(BENDER_LOCK) $(BENDER_YML) | $(LINT_BUILD_DIR) $(LINT_GEN_RTL)
	$(BENDER) script flist-plus $(LINT_TARGS) --suppress E31 > $@

# Per-tile file lists, trimmed with bender's slang extension to the files reachable from each tile.
# `--broken keep` is needed since slang cannot resolve the includes of the generated Snitch wrapper
# package when parsing it standalone.
# The trimming ignores the `-D` defines (bender 0.32.1), so it drops the double-bandwidth VLSU
# selected by `ifdef DOUBLE_BW` in spatz.sv. Add it back next to the VLSU.
$(LINT_BUILD_DIR)/%.f: $(BENDER_LOCK) $(BENDER_YML) | $(LINT_GEN_RTL)
	@mkdir -p $(@D)
	$(BENDER) script flist-plus $(LINT_TARGS) --suppress E31 --top $* --broken keep > $@
	sed -i 's|^\(.*/\)spatz_vlsu\.sv$$|&\n\1spatz_doublebw_vlsu.sv|' $@

# Run Spyglass on the full design
$(LINT_REPORT): $(LINT_DIR)/spyglass.tcl $(LINT_BUILD_DIR)/analyze.tcl | $(LINT_BUILD_DIR)
	cd $(LINT_BUILD_DIR) && LINT_TOP=$(LINT_TOP) $(SG_SHELL) -tcl $< > $(LINT_LOG) 2>&1

# Check the report for the whole design. The tile file lists scope the file waivers of each tile
spyglass: $(LINT_REPORT) $(addprefix $(LINT_BUILD_DIR)/,$(addsuffix .f,$(LINT_TILES)))
	$(LINT_DIR)/check_spyglass_lint.py $< --tiles-dir $(LINT_BUILD_DIR)

# Check the report for the files reachable from a single tile, e.g. `make spyglass-cluster_tile`
# The top level is checked against what no tile needs, so it requires all tile file lists
spyglass-gwaihir_top: $(addprefix $(LINT_BUILD_DIR)/,$(addsuffix .f,$(LINT_TILES)))
$(addprefix spyglass-,$(LINT_TILES)): spyglass-%: $(LINT_REPORT) $(LINT_BUILD_DIR)/%.f
	$(LINT_DIR)/check_spyglass_lint.py $< --tile $* --tiles-dir $(LINT_BUILD_DIR)

spyglass-clean:
	rm -rf $(LINT_BUILD_DIR)

##############
# Simulation #
##############

TB_DUT = tb_gwaihir_top
SIM_DIR = $(GW_ROOT)

include $(GW_ROOT)/target/sim/vsim/vsim.mk
include $(GW_ROOT)/target/sim/vcs/vcs.mk
include $(GW_ROOT)/target/sim/traces.mk

##################
# Snitch cluster #
##################

# Skip the expensive dep tracking (make -pq via list-dependent-make-targets) for
# hw-only and informational goals. For unknown targets (e.g. app names), still run it.
# %-all / %-clean cover all hw-all/hw-clean variants; vsim-% / gw-% cover sim/rdl targets.
# Clean targets never need dep tracking regardless of subsystem.
_GW_NO_DEPS_GOALS := help all clean traces annotate dvt-flist slang-flist \
                     init-pd clean-pd update-pd-commit python-venv% %-all %-clean vsim-% gw-% rdl-% docs%
ifeq ($(filter-out $(_GW_NO_DEPS_GOALS),$(MAKECMDGOALS)),)
# All requested goals are hw-only/informational — skip dep tracking.
else
$(call sn_include_deps)
endif

########
# Misc #
########


.PHONY: dvt-flist dvt-flist-clean slang-flist slang-flist-clean

DVT_FLIST   ?= $(GW_ROOT)/.dvt/default.build
SLANG_FLIST ?= $(GW_ROOT)/sources.flist

dvt-flist: $(DVT_FLIST)
slang-flist: $(SLANG_FLIST)

$(DVT_FLIST) $(SLANG_FLIST): $(BENDER_YML) $(BENDER_LOCK)
	@mkdir -p $(@D)
	$(BENDER) script flist-plus $(COMMON_TARGS) $(SIM_TARGS) --suppress E31 --top tb_gwaihir_top > $@

dvt-flist-clean:
	rm -f $(DVT_FLIST)
slang-flist-clean:
	rm -f $(SLANG_FLIST)

#################
# Documentation #
#################

.PHONY: help

Black=\033[0m
Green=\033[1;32m
help:
	@echo -e "Makefile ${Green}targets${Black} for gwaihir"
	@echo -e "Use 'make <target>' where <target> is one of:"
	@echo -e ""
	@echo -e "${Green}help           	   ${Black}Show an overview of all Makefile targets."
	@echo -e ""
	@echo -e "General targets:"
	@echo -e "${Green}all                  ${Black}Alias for gwaihir-hw-all."
	@echo -e "${Green}clean                ${Black}Alias for gwaihir-hw-clean."
	@echo -e ""
	@echo -e "Source generation targets:"
	@echo -e "${Green}gwaihir-hw-all       ${Black}Build all RTL."
	@echo -e "${Green}gwaihir-hw-clean     ${Black}Clean everything."
	@echo -e "${Green}floo-hw-all          ${Black}Generate FlooNoC RTL."
	@echo -e "${Green}floo-clean           ${Black}Clean FlooNoC RTL."
	@echo -e "${Green}sn-hw-all            ${Black}Generate Snitch Cluster wrapper RTL."
	@echo -e "${Green}sn-hw-clean          ${Black}Clean Snitch Cluster wrapper RTL."
	@echo -e "${Green}htile-hw-all         ${Black}Generate H-tile configuration and RDL."
	@echo -e "${Green}htile-hw-clean       ${Black}Clean H-tile configuration and RDL."
	@echo -e "${Green}htile-pickle         ${Black}Regenerate the H-tile morty pickle."
	@echo -e "${Green}chs-hw-all           ${Black}Generate Cheshire RTL."
	@echo -e "${Green}rdl-markdown         ${Black}Generate RDL Markdown documentation."
	@echo -e "${Green}docs                 ${Black}Generate documentation sources."
	@echo -e "${Green}docs-build           ${Black}Build documentation with Zensical."
	@echo -e "${Green}docs-serve           ${Black}Serve documentation with Zensical and open it in a browser."
	@echo -e "${Green}docs-clean           ${Black}Clean generated documentation files."
	@echo -e ""
	@echo -e "Software:"
	@echo -e "${Green}sw                   ${Black}Compile all software tests."
	@echo -e "${Green}sw-clean             ${Black}Clean all software tests."
	@echo -e "${Green}chs-sw-tests         ${Black}Compile Cheshire software tests."
	@echo -e "${Green}chs-sw-tests-clean   ${Black}Clean Cheshire software tests."
	@echo -e "${Green}sn-tests             ${Black}Compile Snitch software tests."
	@echo -e "${Green}sn-clean-tests       ${Black}Clean Snitch software tests."
	@echo -e ""
	@echo -e "Simulation targets (QuestaSim):"
	@echo -e "${Green}vsim-compile         ${Black}Compile with QuestaSim."
	@echo -e "${Green}vsim-run             ${Black}Run QuestaSim simulation in GUI mode w/o optimization."
	@echo -e "${Green}vsim-run-batch       ${Black}Run QuestaSim simulation in batch mode w/ optimization."
	@echo -e "${Green}vsim-clean           ${Black}Clean QuestaSim simulation files."
	@echo -e ""
	@echo -e "Simulation targets (VCS):"
	@echo -e "${Green}vcs-compile          ${Black}Compile with VCS (with full debug access for Verdi GUI)."
	@echo -e "${Green}vcs-compile-batch    ${Black}Compile with VCS in batch mode (no debug overhead)."
	@echo -e "${Green}vcs-run              ${Black}Run VCS simulation in Verdi GUI mode."
	@echo -e "${Green}vcs-run-batch        ${Black}Run VCS simulation in batch mode."
	@echo -e "${Green}vcs-clean            ${Black}Clean VCS simulation files."
	@echo -e ""
	@echo -e "Additional miscellaneous targets:"
	@echo -e "${Green}traces               ${Black}Generate the better readable traces in .logs/trace_hart_<hart_id>.txt."
	@echo -e "${Green}annotate             ${Black}Annotate the better readable traces in .logs/trace_hart_<hart_id>.s with the source code related with the retired instructions."
	@echo -e "${Green}spyglass             ${Black}Lint the RTL with Spyglass (top: LINT_TOP)."
	@echo -e "${Green}spyglass-<tile>      ${Black}Show the Spyglass violations in the files reachable from <tile>, e.g. spyglass-cluster_tile."
	@echo -e "${Green}spyglass-clean       ${Black}Remove Spyglass build files."
	@echo -e "${Green}dvt-flist            ${Black}Generate a file list for the VSCode DVT plugin."
	@echo -e "${Green}slang-flist          ${Black}Generate a file list for the slang LSP."
	@echo -e "${Green}python-venv          ${Black}Create a Python virtual environment and install the required packages."
	@echo -e "${Green}python-venv-clean    ${Black}Remove the Python virtual environment."
