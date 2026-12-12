# rtl/Makefile — lint, unit tests and CPU program tests for the RV32I CPU
#
#   make lint        verilator --lint-only -Wall on every synthesizable module
#   make test        build and run every unit testbench
#   make test_alu    run one unit testbench
#   make cpu_sim     build the whole-CPU testbench (build/tb_cpu/Vtb_cpu)
#   make cpu_wave    same testbench with VCD waveform output (+wave=<file.vcd>)
#   make waves       run the demo programs in wave/ and draw their waveforms
#   make cputest     assemble tests/*.S and run each one on the whole CPU
#   make rv32ui      official riscv-tests rv32ui suite on the whole CPU
#                    (needs: git submodule update --init third_party/riscv-tests)
#   make all         lint + test + cputest + rv32ui
#   make synth       sv2v + Yosys synthesis check (latches, loops, drivers)
#                    and resource reports in build/synth/
#   make clean
#
# Run one program by hand:
#   ./build/tb_cpu/Vtb_cpu +prog=<file.hex> +trace=<trace.log> [+max=<N>]

VERILATOR ?= verilator
PYTHON    ?= python3
SV2V      ?= sv2v
YOSYS     ?= yosys
BUILD     ?= build

PKG  := rv32_pkg.sv
SRCS := $(PKG) alu.sv regfile.sv imm_gen.sv decoder.sv branch_unit.sv lsu.sv cpu_top.sv

# Synthesizable modules to lint on their own (top-module name = file name)
LINT_TOPS := alu regfile imm_gen decoder branch_unit lsu cpu_top

# Unit testbenches: tb/tb_<name>.sv tests <name>.sv
TESTS := alu regfile imm_gen decoder branch_unit lsu

# Testbenches use fractional delays (#0.1)
TB_TIMESCALE := 1ns/10ps

CPU_SIM  := $(BUILD)/tb_cpu/Vtb_cpu
CPU_WAVE := $(BUILD)/tb_cpu_wave/Vtb_cpu_wave

.PHONY: all lint test cpu_sim cpu_wave waves cputest rv32ui synth clean \
        $(addprefix lint_,$(LINT_TOPS)) $(addprefix test_,$(TESTS))

all: lint test cputest rv32ui

lint: $(addprefix lint_,$(LINT_TOPS))

$(addprefix lint_,$(LINT_TOPS)): lint_%:
	$(VERILATOR) --lint-only -Wall --top-module $* $(SRCS)

test: $(addprefix test_,$(TESTS))

$(addprefix test_,$(TESTS)): test_%:
	mkdir -p $(BUILD)/tb_$*
	$(VERILATOR) --binary -Wall --timescale $(TB_TIMESCALE) --top-module tb_$* \
		-Mdir $(BUILD)/tb_$* -o Vtb_$* $(PKG) $*.sv tb/tb_$*.sv
	./$(BUILD)/tb_$*/Vtb_$*

cpu_sim:
	mkdir -p $(BUILD)/tb_cpu
	$(VERILATOR) --binary -Wall -O3 --timescale $(TB_TIMESCALE) --top-module tb_cpu \
		-Mdir $(BUILD)/tb_cpu -o Vtb_cpu $(SRCS) tb/tb_cpu.sv

# Same testbench with waveform dumping (+wave=<file.vcd>). Separate binary so
# the normal simulator keeps its speed.
cpu_wave:
	mkdir -p $(BUILD)/tb_cpu_wave
	$(VERILATOR) --binary -Wall -O3 --trace -DWAVES --timescale $(TB_TIMESCALE) \
		--top-module tb_cpu -Mdir $(BUILD)/tb_cpu_wave -o Vtb_cpu_wave $(SRCS) tb/tb_cpu.sv

# Waveforms of the demo programs in wave/ (VCD for GTKWave + SVG for the docs)
waves: cpu_wave
	$(PYTHON) wave/make_waves.py --sim $(CPU_WAVE) --out $(BUILD)/waves --svg-dir ../docs/img

cputest: cpu_sim
	$(PYTHON) tests/run_tests.py --sim $(CPU_SIM) --out $(BUILD)/cputests tests/*.S

rv32ui: cpu_sim
	$(PYTHON) ../verification/run_rv32ui.py --out $(BUILD)/rv32ui \
		--cmd "$(CPU_SIM) +prog={hex} +trace={trace}"

synth:
	mkdir -p $(BUILD)/synth
	$(SV2V) $(SRCS) > $(BUILD)/synth/cpu_top.v
	$(YOSYS) -q -l $(BUILD)/synth/yosys.log -s synth/synth.ys
	$(YOSYS) -q -l $(BUILD)/synth/yosys_xilinx.log -s synth/synth_xilinx.ys
	@echo "synthesis check passed: no latches, no combinational loops, no multiple/undriven drivers"
	@echo "reports: $(BUILD)/synth/{stat_hier,stat_generic,ltp,stat_xilinx,check}.txt"

clean:
	rm -rf $(BUILD)
