# Copyright 2025 ETH Zurich and University of Bologna.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Author: Tim Fischer <fischeti@iis.ee.ethz.ch>
#					Lorenzo Leone <fischeti@iis.ee.ethz.ch>

#TODO(lleone): remove if not necessary to redefine. Fix the bender version somewhere
BENDER ?= bender
#TODO(lleone): remove if not necessary to redefine
CHS_ROOT ?= $(shell $(BENDER) path cheshire)
#TODO(lleone): remove if not necessary to redefine
SN_ROOT ?= $(shell $(BENDER) path snitch_cluster)
IDMA_ROOT ?= $(shell $(BENDER) path idma)

GW_SW_DIR = $(GW_ROOT)/sw
GW_CHS_SW_DIR = $(GW_SW_DIR)/cheshire
GW_SNITCH_SW_DIR = $(GW_SW_DIR)/snitch

GW_INCDIR = $(GW_SW_DIR)/include

-include $(PD_DIR)/sw/sw.mk
-include $(PCIE_DIR)/sw/sw.mk
-include $(LPDDR_DIR)/sw/sw.mk
-include $(UCIE_DIR)/sw/sw.mk
-include $(PLL_DIR)/sw/sw.mk

####################
## Snitch Cluster ##
####################

SN_RUNTIME_SRCDIR    = $(GW_SNITCH_SW_DIR)/runtime/impl
SN_RUNTIME_BUILDDIR  = $(GW_SNITCH_SW_DIR)/runtime/build
SN_RUNTIME_INCDIRS  += $(GW_INCDIR)
SN_RUNTIME_INCDIRS  += $(GW_GEN_SW_DIR)
SN_RUNTIME_INCDIRS  += $(GW_SNITCH_SW_DIR)/runtime/src
SN_RUNTIME_HAL_HDRS  = $(GW_GEN_SW_DIR)/gw_addrmap_32b.h
SN_RUNTIME_HAL_HDRS += $(GW_GEN_SW_DIR)/gw_raw_addrmap_32b.h
SN_RUNTIME_HAL_HDRS += $(GW_GEN_SW_DIR)/gw_noc_cfg.h
SN_RUNTIME_HAL_HDRS += $(GW_GEN_SW_DIR)/htile_cfg.h

#TODO(lleone): do we need this?
SN_RVTESTS_BUILDDIR = $(GW_SNITCH_SW_DIR)/riscv-tests/build

SN_TESTS_BUILDDIR = $(GW_SNITCH_SW_DIR)/tests/build
SN_TESTS_INCDIRS  = $(SN_ROOT)/sw/kernels/blas

SN_BUILD_APPS = OFF

SN_APPS  = $(GW_SNITCH_SW_DIR)/apps/gemm_2d
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/gemm
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/axpy_iommu
SN_APPS += $(SN_ROOT)/sw/kernels/dnn/flashattention_2
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/fused_concat_linear
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/mha
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/summa_gemm
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/power_benchmarks
# Spatz kernels
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/spatz-fmatmul
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/spatz-fgemv
# Spatz PACE kernels
SN_APPS += $(GW_SNITCH_SW_DIR)/apps/spatz_pace_loop

SN_TESTS = $(filter-out %/surya_mx.c %/datamover.c %/datamover_stress.c,$(wildcard $(GW_SNITCH_SW_DIR)/tests/*.c))

############
## H tile ##
############

# The Surya and datamover HALs at the revisions of the pickled H tile.
HTILE_SW_DIR             = $(GW_GEN_DIR)/htile_sw
HTILE_REV_surya-mx       = 92f612253b725e23a1395665e168eaa36e4b2fe4
HTILE_REV_datamover      = 2e7ebf8dccdb0ea895f2d885e2c6e9dd1176337b
HTILE_HALS               = $(HTILE_SW_DIR)/surya-mx/sw $(HTILE_SW_DIR)/datamover/sw

$(HTILE_HALS): $(HTILE_SW_DIR)/%/sw:
	rm -rf $(@D) && mkdir -p $(@D)
	git -C $$($(BENDER) path $*) archive $(HTILE_REV_$*) sw | tar -x -C $(@D)

# The H tile has its own cluster config, so a sub-make builds its runtime and tests into `htile/`.
ifdef GW_HTILE_RUNTIME
SN_BUILD_TESTS           = OFF
SN_TESTS                 = $(SN_ROOT)/sw/tests/src/simple.c $(GW_SNITCH_SW_DIR)/tests/surya_mx.c
SN_TESTS                += $(GW_SNITCH_SW_DIR)/tests/datamover.c
SN_TESTS                += $(GW_SNITCH_SW_DIR)/tests/datamover_stress.c
SN_RUNTIME_BUILDDIR     := $(SN_RUNTIME_BUILDDIR)/htile
SN_TESTS_BUILDDIR       := $(SN_TESTS_BUILDDIR)/htile
SN_RUNTIME_RISCV_CFLAGS += -DGW_HTILE_RUNTIME
SN_TESTS_RISCV_CFLAGS   += -DGW_HTILE_RUNTIME
# TODO: Surya-MX hangs without this. Spatz has no FP64 math, so the real fix is probably
# a -march without D in snitch_cluster sw/toolchain.mk.
SN_RUNTIME_RISCV_CFLAGS += -mno-implicit-float
SN_TESTS_RISCV_CFLAGS   += -mno-implicit-float
# The datamover HAL must match the H tile datamover: a 512-bit port plus one bank word, no im2col.
SN_TESTS_RISCV_CFLAGS   += -DDATAMOVER_BANDWIDTH=576 -DDATAMOVER_MISALIGNED_ACCESSES=1 -DDATAMOVER_ENABLE_IM2COL=0
# The Surya and datamover HALs and the generated Surya workload.
SN_TESTS_INCDIRS += $(HTILE_SW_DIR)/surya-mx/sw
SN_TESTS_INCDIRS += $(HTILE_SW_DIR)/datamover/sw
SN_TESTS_INCDIRS += $(GW_SNITCH_SW_DIR)/tests/data/surya_mx
else
SN_TESTS_INCDIRS += $(shell $(BENDER) path datamover)/sw
endif

$(GW_GEN_SW_DIR)/gw_noc_cfg.h: $(SN_RUNTIME_SRCDIR)/gw_noc_cfg.h.tpl $(FLOO_CFG)
	$(FLOO_GEN) template -c $(FLOO_CFG) $(FLOO_PARAMS) -o $(GW_GEN_SW_DIR) --no-format $<

include $(SN_ROOT)/make/sw.mk

$(GW_GEN_SW_DIR)/htile_cfg.h: $(HTILE_CFG) $(SN_CLUSTER_GEN) $(SN_CLUSTER_GEN_SRC) $(SN_SNITCH_CLUSTER_CFG_H_TPL) | $(GW_GEN_SW_DIR)
	$(SN_CLUSTER_GEN) -c $< -o $@ --template $(SN_SNITCH_CLUSTER_CFG_H_TPL)

ifndef GW_HTILE_RUNTIME
.PHONY: gw-htile-tests
sn-tests: gw-htile-tests
gw-htile-tests: | $(SN_RUNTIME_HAL_HDRS) $(HTILE_HALS)
	$(MAKE) sn-tests GW_HTILE_RUNTIME=1
endif

##############
## Cheshire ##
##############

GW_LINK_MODE ?= spm

# We need to include the address map and snitch cluster includes
CHS_SW_INCLUDES += -I$(GW_INCDIR)
CHS_SW_INCLUDES += -I$(SN_RUNTIME_SRCDIR)
CHS_SW_INCLUDES += -I$(GW_GEN_SW_DIR)
CHS_SW_INCLUDES += -I$(IDMA_ROOT)/target/sw
CHS_SW_INCLUDES += -I$(IDMA_ROOT)/test

# Collect tests, which should be built for all modes, and their .dump targets
GW_CHS_SW_TEST_SRC   += $(wildcard $(GW_CHS_SW_DIR)/tests/*.c)
GW_CHS_SW_TEST_SRC_S += $(wildcard $(GW_CHS_SW_DIR)/tests/*.S)
GW_CHS_SW_TEST_DUMP  += $(GW_CHS_SW_TEST_SRC:.c=.$(GW_LINK_MODE).dump) $(patsubst %.$(GW_LINK_MODE).S,%.$(GW_LINK_MODE).dump,$(GW_CHS_SW_TEST_SRC_S))
GW_CHS_SW_TEST_ELF  += $(GW_CHS_SW_TEST_SRC:.c=.$(GW_LINK_MODE).elf) $(patsubst %.$(GW_LINK_MODE).S,%.$(GW_LINK_MODE).elf,$(GW_CHS_SW_TEST_SRC_S))

GW_CHS_SW_TEST = $(GW_CHS_SW_TEST_DUMP)

$(GW_CHS_SW_TEST_DUMP): $(GW_CHS_SW_TEST_ELF)
$(GW_CHS_SW_TEST_ELF): $(GW_GEN_SW_DIR)/gw_addrmap_64b.h $(GW_GEN_SW_DIR)/gw_raw_addrmap_64b.h $(SN_RUNTIME_HAL_HDRS)

.PHONY: chs-sw-tests chs-sw-tests-clean

chs-sw-tests: $(GW_CHS_SW_TEST)

chs-sw-tests-clean:
	rm -f $(GW_CHS_SW_TEST_DUMP)
	rm -f $(GW_CHS_SW_TEST_ELF)

#########################
# General Phony targets #
#########################

# Alias targets to align them with top-level naming convention
sn-tests-clean: sn-clean-tests
sn-runtime-clean: sn-clean-runtime
sn-apps-clean: sn-clean-apps

.PHONY: sw sw-tests sw-clean sw-tests-clean
sw sw-tests: chs-sw-tests sn-tests sn-apps

sw-clean sw-tests-clean: chs-sw-tests-clean sn-tests-clean sn-runtime-clean sn-apps-clean
	rm -rf $(GW_GEN_SW_DIR)
