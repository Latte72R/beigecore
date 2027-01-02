# コマンドラインで-jが指定されていなければ全CPUを使用する
ifeq ($(filter -j% --jobs%,$(MAKEFLAGS)),)
MAKEFLAGS += -j$(shell nproc)
endif

PROJECT := core
SIM_TOP := top

FILELIST := $(PROJECT).f
TB := src/tb_verilator.cpp
OBJ_DIR := obj_dir
SIM := sim

VERILATOR_FLAGS ?= -DTEST_MODE
VERILATOR_CPPFLAGS := $(filter -D%,$(VERILATOR_FLAGS))
VERYL_SRCS := $(wildcard src/*.veryl)

DELAY_SIM_DIR := $(OBJ_DIR)_delay
DELAY_SIM := $(DELAY_SIM_DIR)/sim
DELAY_VERILATOR_FLAGS ?= -DTEST_MODE -DRAM_DELAY
DELAY_VERILATOR_CPPFLAGS := $(filter -D%,$(DELAY_VERILATOR_FLAGS))
RV_DELAY_RESULT_DIR ?= results/delay
RV_DELAY_CYCLES ?= 1000000

DEBUG_SIM_DIR := $(OBJ_DIR)_debug
DEBUG_SIM := $(DEBUG_SIM_DIR)/V$(PROJECT)_$(SIM_TOP)
DEBUG_VERILATOR_FLAGS ?= $(VERILATOR_FLAGS) -DENABLE_DEBUG_INPUT
DEBUG_VERILATOR_CPPFLAGS := $(filter -D%,$(DEBUG_VERILATOR_FLAGS))

KONATA_SIM_DIR := $(OBJ_DIR)_konata
KONATA_SIM := $(KONATA_SIM_DIR)/konata-sim
KONATA_VERILATOR_FLAGS ?= -DLOG_PIPELINE -DVL_USER_FINISH
KONATA_VERILATOR_CPPFLAGS := $(filter -D%,$(KONATA_VERILATOR_FLAGS))
KONATA_RAM ?= test/sample.hex
KONATA_CYCLES ?= 1000
KONATA_LOG ?= results/konata.log
KONATA_RAW ?= results/konata.raw

SYNTH_TOP ?= top
SYNTH_PARTS ?= top
TIMING_PATHS ?= 1

RV_TEST_DIR ?= share/riscv-tests
RV_TEST_FILTER ?= rv64ui-p- rv64um-p- rv64uc-p- rv64ua-p-
RV_TEST_EXCLUDE ?= ma_data
RV_PRIV_TESTS ?= \
	rv64mi-p-csr rv64mi-p-illegal rv64mi-p-ma_fetch rv64mi-p-sbreak rv64mi-p-scall \
	rv64si-p-csr rv64si-p-ma_fetch rv64si-p-sbreak rv64si-p-scall rv64si-p-wfi

BOOTROM_HEX := test/bootrom.hex

RISCV_CC ?= riscv64-unknown-elf-gcc
RISCV_OBJCOPY ?= riscv64-unknown-elf-objcopy
DEBUG_ADDR ?= 0x40000000
DEBUG_DIR ?= $(OBJ_DIR)/debug
DEBUG_NAME := $(basename $(notdir $(FILE)))
DEBUG_SOURCE = $(wildcard $(FILE))
DEBUG_ELF := $(DEBUG_DIR)/$(DEBUG_NAME).elf
DEBUG_BIN := $(DEBUG_DIR)/$(DEBUG_NAME).bin
DEBUG_HEX := $(DEBUG_BIN).hex

COREMARK_DIR ?= share/coremark
COREMARK_ITERATIONS ?= 1
COREMARK_CYCLES ?= 0
COREMARK_DBG_ADDR ?= 0x80001000
COREMARK_RESULT ?= results/coremark.txt
COREMARK_HEX ?= $(COREMARK_DIR)/build/coremark.riscv.bin.hex

VERTOS_DIR ?= ../vertos

VERTOS_BIN := $(abspath \
	$(VERTOS_DIR)/target/riscv64imac-unknown-none-elf/release/vertos.bin)

BOOTROM_SOURCE := $(VERTOS_DIR)/boot/bootrom.S
BOOTROM_LINKER := $(VERTOS_DIR)/boot/bootrom.ld
BEIGECORE_DTS := $(VERTOS_DIR)/platform/beigecore.dts
BIN2HEX := $(VERTOS_DIR)/tools/bin2hex.py

OS_SIM_DIR := $(OBJ_DIR)_os
OS_SIM := $(OS_SIM_DIR)/sim

BOOT_DIR := $(OS_SIM_DIR)/boot
OS_BOOTROM_HEX := $(BOOT_DIR)/bootrom.hex
BOOTROM_ELF := $(BOOT_DIR)/bootrom.elf
BOOTROM_BIN := $(BOOT_DIR)/bootrom.bin

DTC ?= dtc
BEIGECORE_DTB := $(OBJ_DIR)/beigecore.dtb

OPENSBI_DIR := $(VERTOS_DIR)/third_party/opensbi
OPENSBI_TOOLCHAIN := LLVM=1 \
	CC=$(abspath $(VERTOS_DIR)/tools/opensbi-clang)

OPENSBI_OS_BUILD := $(abspath $(OBJ_DIR)/opensbi-os)
OPENSBI_OS_BIN := \
	$(OPENSBI_OS_BUILD)/platform/generic/firmware/fw_payload.bin
OPENSBI_OS_HEX := $(OBJ_DIR)/vertos.bin.hex

OPENSBI_ARGS := PLATFORM=generic \
	PLATFORM_RISCV_XLEN=64 \
	PLATFORM_RISCV_ABI=lp64 \
	PLATFORM_RISCV_ISA=rv64imac_zicsr_zifencei \
	FW_TEXT_START=0x80000000 \
	FW_PAYLOAD=y \
	FW_PAYLOAD_OFFSET=0x200000 \
	FW_PAYLOAD_FDT_OFFSET=0x600000 \
	FW_FDT_PATH=$(abspath $(BEIGECORE_DTB))

.DEFAULT_GOAL := help

.PHONY: help build clean sim test riscv-tests riscv-tests-delay unit-tests guest-tests guest-tests-delay regression-tests debug konata bench synth synth-top

help: ## Show this help
	@awk 'BEGIN {FS = ":.*?## "}; /^[a-zA-Z_-]+:.*?## / {printf "\033[36m%-12s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: $(FILELIST) ## Format and build Veryl sources

$(FILELIST): $(VERYL_SRCS) Veryl.toml Veryl.lock
	veryl fmt
	veryl build

clean: ## Clean generated files
	veryl clean
	rm -rf $(OBJ_DIR) $(DELAY_SIM_DIR) $(DEBUG_SIM_DIR) $(KONATA_SIM_DIR) $(OS_SIM_DIR) $(REG_DIR) $(RV_DELAY_RESULT_DIR) test/regression/__pycache__

$(OBJ_DIR)/$(SIM): $(FILELIST) $(VERYL_SRCS) $(TB) Makefile
	verilator --cc $(VERILATOR_FLAGS) \
		$(if $(VERILATOR_CPPFLAGS),-CFLAGS "$(VERILATOR_CPPFLAGS)") \
		-f $(FILELIST) \
		--exe $(TB) \
		--top-module $(PROJECT)_$(SIM_TOP) \
		--Mdir $(OBJ_DIR)
	$(MAKE) -C $(OBJ_DIR) -f V$(PROJECT)_$(SIM_TOP).mk
	mv $(OBJ_DIR)/V$(PROJECT)_$(SIM_TOP) $(OBJ_DIR)/$(SIM)

$(DELAY_SIM): $(FILELIST) $(VERYL_SRCS) $(TB) Makefile
	verilator --cc $(DELAY_VERILATOR_FLAGS) \
		$(if $(DELAY_VERILATOR_CPPFLAGS),-CFLAGS "$(DELAY_VERILATOR_CPPFLAGS)") \
		-f $(FILELIST) \
		--exe $(TB) \
		--top-module $(PROJECT)_$(SIM_TOP) \
		--Mdir $(DELAY_SIM_DIR)
	$(MAKE) -C $(DELAY_SIM_DIR) -f V$(PROJECT)_$(SIM_TOP).mk
	mv $(DELAY_SIM_DIR)/V$(PROJECT)_$(SIM_TOP) $(DELAY_SIM)

$(DEBUG_SIM): $(FILELIST) $(VERYL_SRCS) $(TB) Makefile
	verilator --cc $(DEBUG_VERILATOR_FLAGS) \
		$(if $(DEBUG_VERILATOR_CPPFLAGS),-CFLAGS "$(DEBUG_VERILATOR_CPPFLAGS)") \
		-f $(FILELIST) \
		--exe $(TB) \
		--top-module $(PROJECT)_$(SIM_TOP) \
		--Mdir $(DEBUG_SIM_DIR)
	$(MAKE) -C $(DEBUG_SIM_DIR) -f V$(PROJECT)_$(SIM_TOP).mk

$(KONATA_SIM): $(FILELIST) $(VERYL_SRCS) $(TB) Makefile
	verilator --cc $(KONATA_VERILATOR_FLAGS) \
		$(if $(KONATA_VERILATOR_CPPFLAGS),-CFLAGS "$(KONATA_VERILATOR_CPPFLAGS)") \
		-f $(FILELIST) \
		--exe $(TB) \
		--top-module $(PROJECT)_$(SIM_TOP) \
		--Mdir $(KONATA_SIM_DIR)
	$(MAKE) -C $(KONATA_SIM_DIR) -f V$(PROJECT)_$(SIM_TOP).mk
	mv $(KONATA_SIM_DIR)/V$(PROJECT)_$(SIM_TOP) $(KONATA_SIM)

$(OS_SIM): $(FILELIST) $(VERYL_SRCS) $(TB) Makefile
	verilator --cc \
			-f $(FILELIST) \
			--exe $(TB) \
			--top-module $(PROJECT)_$(SIM_TOP) \
			--Mdir $(OS_SIM_DIR)
	$(MAKE) -C $(OS_SIM_DIR) \
			-f V$(PROJECT)_$(SIM_TOP).mk
	mv $(OS_SIM_DIR)/V$(PROJECT)_$(SIM_TOP) $(OS_SIM)

sim: $(OBJ_DIR)/$(SIM) ## Build the Verilator simulator

test: ## Run riscv-tests followed by regression-tests
	$(MAKE) riscv-tests
	$(MAKE) regression-tests

riscv-tests: $(OBJ_DIR)/$(SIM) ## Run the RISC-V ISA tests
	@status=0; \
	for filter in $(RV_TEST_FILTER); do \
		echo "== $$filter =="; \
		python3 test/test.py --rom $(BOOTROM_HEX) -r $(foreach pattern,$(RV_TEST_EXCLUDE),--exclude $(pattern)) \
			-o results/$$filter $(OBJ_DIR)/$(SIM) $(RV_TEST_DIR) $$filter || status=$$?; \
	done; \
	echo "== priv (exact) =="; \
	python3 test/test.py --rom $(BOOTROM_HEX) -r --exact \
		-o results/priv $(OBJ_DIR)/$(SIM) $(RV_TEST_DIR) $(RV_PRIV_TESTS) || status=$$?; \
	exit $$status

riscv-tests-delay: $(DELAY_SIM) ## Run the RISC-V ISA tests with fixed and random RAM delay
	@status=0; \
	for profile in "fixed:5:5:0:0x1234" "random:2:10:1:0xace1"; do \
		old_ifs=$$IFS; IFS=:; set -- $$profile; IFS=$$old_ifs; \
		name=$$1; dmin=$$2; dmax=$$3; stall=$$4; seed=$$5; \
		echo "=== RAM_DELAY $$name (min=$$dmin max=$$dmax stall=$$stall seed=$$seed) ==="; \
		for filter in $(RV_TEST_FILTER); do \
			echo "== $$name / $$filter =="; \
			RAM_DELAY_MIN=$$dmin RAM_DELAY_MAX=$$dmax RAM_DELAY_STALL=$$stall RAM_DELAY_SEED=$$seed \
			python3 test/test.py --rom $(BOOTROM_HEX) -r -t 30 --cycles $(RV_DELAY_CYCLES) \
				$(foreach pattern,$(RV_TEST_EXCLUDE),--exclude $(pattern)) \
				-o $(RV_DELAY_RESULT_DIR)/$$name/$$filter $(DELAY_SIM) $(RV_TEST_DIR) $$filter || status=$$?; \
		done; \
		echo "== $$name / priv (exact) =="; \
		RAM_DELAY_MIN=$$dmin RAM_DELAY_MAX=$$dmax RAM_DELAY_STALL=$$stall RAM_DELAY_SEED=$$seed \
		python3 test/test.py --rom $(BOOTROM_HEX) -r -t 30 --cycles $(RV_DELAY_CYCLES) --exact \
			-o $(RV_DELAY_RESULT_DIR)/$$name/priv $(DELAY_SIM) $(RV_TEST_DIR) $(RV_PRIV_TESTS) || status=$$?; \
	done; \
	exit $$status

debug: $(DEBUG_SIM) ## Build and run FILE (for example: make debug FILE=test/debug_output.c)
	@test -n "$(FILE)" || { \
		echo "Usage: make debug FILE=<source file>"; \
		exit 2; \
	}
	@test -f "$(DEBUG_SOURCE)" || { \
		echo "Source file not found: $(FILE)"; \
		exit 2; \
	}
	@mkdir -p $(DEBUG_DIR)
	$(RISCV_CC) -nostartfiles -nostdlib -fno-builtin -mcmodel=medany \
		-T test/link.ld -march=rv64imad "$(DEBUG_SOURCE)" test/entry.S -o $(DEBUG_ELF)
	$(RISCV_OBJCOPY) $(DEBUG_ELF) -O binary $(DEBUG_BIN)
	python3 test/bin2hex.py 8 $(DEBUG_BIN) > $(DEBUG_HEX)
	DBG_ADDR=$(DEBUG_ADDR) $(DEBUG_SIM) $(BOOTROM_HEX) $(DEBUG_HEX)

konata: $(KONATA_SIM) ## Generate a Konata pipeline trace
	@mkdir -p $(dir $(KONATA_LOG)) $(dir $(KONATA_RAW))
	@DBG_ADDR=$(DEBUG_ADDR) $(KONATA_SIM) \
		$(BOOTROM_HEX) $(KONATA_RAM) $(KONATA_CYCLES) > $(KONATA_RAW)
	@python3 test/konata.py $(KONATA_RAW) > $(KONATA_LOG)
	@echo "Konata trace: $(KONATA_LOG)"

bench: $(KONATA_SIM) ## Build and run CoreMark with a Konata trace
	@test -f "$(COREMARK_DIR)/core_main.c" || { \
		echo "CoreMark submodule is missing. Run: git submodule update --init --recursive"; \
		exit 1; \
	}
	$(MAKE) -C $(COREMARK_DIR) coremark COREMARK_ITERATIONS=$(COREMARK_ITERATIONS)
	@mkdir -p $(dir $(COREMARK_RESULT)) $(dir $(KONATA_LOG)) $(dir $(KONATA_RAW))
	@DBG_ADDR=$(COREMARK_DBG_ADDR) $(KONATA_SIM) \
		$(BOOTROM_HEX) $(COREMARK_HEX) $(COREMARK_CYCLES) \
		> $(KONATA_RAW) 2> $(COREMARK_RESULT); \
	status=$$?; \
	python3 test/konata.py $(KONATA_RAW) > $(KONATA_LOG) || status=$$?; \
	tail -n 5 $(COREMARK_RESULT); \
	echo "Konata trace: $(KONATA_LOG)"; \
	exit $$status

synth: ## Synthesize top-level blocks separately, excluding RAM/ROM
	@set -e; \
	for top in $(SYNTH_PARTS); do \
		printf '\n--- synth: %s ---\n' "$$top"; \
		veryl synth --quiet --top "$$top" \
			--timing-paths $(TIMING_PATHS) \
			--dump-timing \
			--dump-area; \
	done

$(BOOTROM_ELF): $(BOOTROM_SOURCE) $(BOOTROM_LINKER)
	@mkdir -p $(BOOT_DIR)
	$(RISCV_CC) -nostartfiles -nostdlib -mabi=lp64 \
			-march=rv64imac_zicsr_zifencei \
			-T $(BOOTROM_LINKER) \
			$(BOOTROM_SOURCE) \
			-o $@

$(BOOTROM_BIN): $(BOOTROM_ELF)
	$(RISCV_OBJCOPY) $< -O binary $@

$(OS_BOOTROM_HEX): $(BOOTROM_BIN) $(BIN2HEX)
	python3 $(BIN2HEX) 8 $< > $@

$(BEIGECORE_DTB): $(BEIGECORE_DTS)
	@mkdir -p $(dir $@)
	$(DTC) -I dts -O dtb -o $@ $<

.PHONY: vertos-kernel

vertos-kernel:
	$(MAKE) -C $(VERTOS_DIR) build

$(OPENSBI_OS_BIN): vertos-kernel $(BEIGECORE_DTB) \
					$(OPENSBI_DIR)/Makefile
	$(MAKE) -C $(OPENSBI_DIR) \
			O=$(OPENSBI_OS_BUILD) \
			$(OPENSBI_TOOLCHAIN) \
			$(OPENSBI_ARGS) \
			FW_PAYLOAD_PATH=$(VERTOS_BIN)

$(OPENSBI_OS_HEX): $(OPENSBI_OS_BIN) $(BIN2HEX)
	python3 $(BIN2HEX) 8 $< > $@

.PHONY: vertos-kernel os-image run-os

os-image: $(OS_BOOTROM_HEX) $(OPENSBI_OS_HEX)

run-os: $(OS_SIM) os-image
	$(OS_SIM) $(OS_BOOTROM_HEX) $(OPENSBI_OS_HEX)

REG_DIR := $(OBJ_DIR)_regression
UNIT_DIR := test/regression/unit
UNIT_BUILD := $(REG_DIR)/unit
UNIT_NAMES := core amo csr arbiter delay
UNIT_VERILATOR_FLAGS := --binary --timing --assert --output-split-cfuncs 0

.PHONY: $(addprefix unit-,$(UNIT_NAMES))
.PRECIOUS: $(UNIT_BUILD)/%/sim

unit-tests: $(addprefix unit-,$(UNIT_NAMES)) ## Run all SystemVerilog unit tests

$(addprefix unit-,$(UNIT_NAMES)): unit-%: $(UNIT_BUILD)/%/sim
	@log=$(UNIT_BUILD)/$*.log; \
	timeout 60 $< >$$log 2>&1 || { cat $$log; exit 1; }; \
	cat $$log; \
	grep -Fxq "UNIT DONE" $$log || { echo "ERROR: missing UNIT DONE in $$log"; exit 1; }

guest-tests: $(REG_DIR)/Vcore_top ## Run lint, directed guest tests, and boot ROM isolation
	verilator --lint-only -DSYNTHESIS -f $(FILELIST) --top-module core_top
	@echo "PASS 46 synthesis lint"
	python3 test/regression/run.py $(REG_DIR) $(BOOTROM_HEX) $(RISCV_CC) $(RISCV_OBJCOPY) $(RV_TEST_FILTER)
ifneq ($(wildcard $(BOOTROM_SOURCE)),)
	cp $(BOOTROM_HEX) $(REG_DIR)/original.hex
	$(MAKE) -B BOOT_DIR=$(REG_DIR)/boot $(REG_DIR)/boot/bootrom.hex
	cmp $(BOOTROM_HEX) $(REG_DIR)/original.hex
	timeout 120 $(MAKE) debug FILE=test/debug_output.c </dev/null >$(REG_DIR)/debug.log
	grep -Fx 'Hello,world!' $(REG_DIR)/debug.log
	@echo "PASS 47 boot ROM isolation"
else
	@echo "SKIP 47 missing $(BOOTROM_SOURCE)"
endif

guest-tests-delay: $(DELAY_SIM) ## Run selected timing-independent guest tests under RAM delay
	@mkdir -p $(REG_DIR)/delay
	@set -e; \
	for c in 56 57 58 59 60; do \
		$(RISCV_CC) -nostdlib -march=rv64imac_zicsr -mabi=lp64 \
			-Wl,-Ttext=0x80000000 -DCASE=$$c test/regression/guest.S -o $(REG_DIR)/delay/$$c; \
		$(RISCV_OBJCOPY) -O binary $(REG_DIR)/delay/$$c $(REG_DIR)/delay/$$c.bin; \
		python3 test/bin2hex.py 8 $(REG_DIR)/delay/$$c.bin > $(REG_DIR)/delay/$$c.hex; \
		for profile in "fixed:5:5:0:0x1234" "random:2:10:1:0xace1"; do \
			old_ifs=$$IFS; IFS=:; set -- $$profile; IFS=$$old_ifs; \
			name=$$1; dmin=$$2; dmax=$$3; stall=$$4; seed=$$5; \
			log=$(REG_DIR)/delay/$${c}_$${name}.log; \
			DBG_ADDR=0x80005000 RAM_DELAY_MIN=$$dmin RAM_DELAY_MAX=$$dmax \
			RAM_DELAY_STALL=$$stall RAM_DELAY_SEED=$$seed \
			timeout 30 $(DELAY_SIM) $(BOOTROM_HEX) $(REG_DIR)/delay/$$c.hex 200000 \
				</dev/null >$$log 2>&1 || true; \
			grep -Fq "Psystem poweroff" $$log || { echo "FAIL guest-delay $$c ($$name)"; cat $$log; exit 1; }; \
			echo "PASS guest-delay $$c ($$name)"; \
		done; \
	done

regression-tests: ## Run unit tests and directed regression tests
	$(MAKE) unit-tests
	$(MAKE) guest-tests

$(REG_DIR)/Vcore_top: $(FILELIST) $(VERYL_SRCS) $(TB) test/regression/monitor.sv Makefile
	@mkdir -p $(REG_DIR)
	+verilator --cc --build -j 4 -DLOG_PIPELINE -f $(FILELIST) test/regression/monitor.sv \
		--exe $(abspath $(TB)) --top-module core_top --Mdir $(REG_DIR)

$(UNIT_BUILD)/%/sim: $(UNIT_DIR)/%.sv $(UNIT_DIR)/common.svh $(UNIT_DIR)/dpi_stubs.cpp $(FILELIST) $(VERYL_SRCS) Makefile
	@mkdir -p $(@D)
	+verilator $(UNIT_VERILATOR_FLAGS) -j 2 -I$(UNIT_DIR) -f $(FILELIST) $< $(abspath $(UNIT_DIR)/dpi_stubs.cpp) \
		--top-module unit_$* --Mdir $(@D) -o sim
	@if grep -lE '__Vtiming__[0-9]+__[0-9]+\(' $(@D)/*.cpp >/dev/null 2>&1; then \
		echo "ERROR: Verilator split coroutine in $(@D)"; \
		rm -f $@; \
		exit 1; \
	fi
