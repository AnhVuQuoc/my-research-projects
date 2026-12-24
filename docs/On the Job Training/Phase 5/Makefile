# =============================================================================
# Makefile: Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)   Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
#   make rom         assemble programs/p5_main.asm -> src/prog_rom.v + fpga/firmware.mem
#   make sim         whole chip testbench tb_soc (RTL, 10 checks, waveform sim/tb_soc.vcd)
#   make unit        bus fabric x4 (no wait, APB_WAIT, AXI_WAIT, both) + SAR synchronizer
#   make regress     Phase 3 / Phase 4 regression on the P5 CPU and Timer/ADC files
#   make exp         experiments E0..E4 -> sim/experiments.txt
#   make waves       all VCDs (sim, axi_waves, exp_waves) + PNG of all 17 views (waves/INDEX.md)
#   make shot        one view again: make shot VIEW=p5_05_decerr (names in waves/shots.txt)
#   make axi_waves   Rev 2: whole-run VCD of every AXI/APB wire + 2 grouped views
#   make exp_waves   Rev 2: one VCD per experiment in sim/exp/ + views p5_09, p5_10 (EXPS="e1 e5")
#   make schematic   RTL schematic SVG + PNG of every module into schematics/ (MODS="cpu_core dma8" for some)
#   make pynq_sim    PYNQ-Z2 block seen from the ARM (AXI4-Lite BFM)
#   make cosim       the real Python driver against the RTL (named pipes)
#   make test_all    sim + unit + regress + pynq_sim + cosim, one line each
#   make synth       Yosys synthesis to sky130_fd_sc_hd
#   make sta         pre-layout STA (tt), reset net excluded as in the course
#   make sta_fmax    pre-layout STA at tt / ss / ff with Fmax
#   make sta_repair  why STA before layout is negative, effect of buffering
#   make lec         Yosys equivalence check RTL vs netlist
#   make gls         gate-level simulation of the netlist (868 clocks per bit)
#   make flow        RTL to GDS with config.json = Rev 3.1 signoff (run_r37 recipe, make flow TAG=name)
#   make flow_closure RTL to GDS with config_closure.json (DELAY synthesis,
#                    post-GRT resizer, heuristic diodes)
#   make flow_regdone RTL to GDS with `define REG_DONE (registered bus response)
#   make flow_antenna RTL to GDS with more antenna repair (config_antenna.json)
#   make synth_regdone  the REG_DONE netlist (results/risc8_soc_top_regdone.synth.v)
#   make summary     signoff table of a run, make corners: timing by corner
#   make png         layout/layout_<run>.png from a run's GDS (KLayout)
#                    (RUN=runs/<tag>, default: the newest run)
#   make fpga_check  Yosys synth_xilinx of the PYNQ-Z2 block (resource estimate)
#   make vivado      bitstream + .hwh for the PYNQ-Z2 (needs Vivado on the PATH)
#   make check_env   which tools and PDK the Makefile will use
# Rev 2:
#   make systest     CPU firmware test of DMA, interrupt controller, bus error
#                    capture and clock gate (also part of make unit)
#   make formal      Yosys + yosys-smtbmc + Z3: arbiter (BMC + k-induction,
#                    3 mutants), interconnect timeout (BMC) -> reports/formal.log
#   make flow_final  RTL to GDS with config.json, the Rev 2 signoff layout
#                    (config_r2_delay.json: the DELAY 1 trial, see the report)
#   make gls_sdf     post-layout GLS with SDF delays (RUN=runs/<tag> CORNER=... PERIOD=ns)
#   make power_vcd   activity power of the routed chip, clock gate as built and
#                    held open (RUN=runs/<tag>)
#   make fanout      max fanout violations split into clock tree / data nets
#   make skew        Rev 3: clock arrival per branch and flip-flop skew (RUN=runs/<tag> SKEW_CORNER=tt|ss|ff)
#   make flow_r33    the _AG recipe without CTS_SINK_CLUSTERING_SIZE (timing met, 46 max fanout violations)
#   make flow_r32    the _AG recipe word for word (CTS_SINK_CLUSTERING_SIZE 12), run_r32
#   make flow_r34    patch 18: run_r33 + set_max_fanout 9 during PnR (data nets with an antenna diode)
#   make flow_r35    patch 18: run_r34 + CTS clusters of at most 10 sinks + CTS_BALANCE_LEVELS (obsolete, no effect)
#   make flow_r36    patch 19: run_r35 + CTS_DISTANCE_BETWEEN_BUFFERS 60 (buffers on the H tree, root fanout)
#   make flow_r37    patch 19: run_r35 + CTS_DISTANCE_BETWEEN_BUFFERS 40 = Rev 3.1 signoff (config.json)
#   make flow_r33b   fallback: run_r33 plus CTS_BALANCE_LEVELS true (only if run_r33 fails the skew row only)
#   make summary     signoff page, all 9 corners (RUN=runs/<tag>), run 'make derate' first (patch 15)
#   make proof       Rev 3.1: every signoff proof of a run into proof/<tag>/ with INDEX.md (RUN=runs/<tag>)
#   make derate      setup and hold at the 9 corners with a 5 % timing derate (RUN, DERATE_PCT), tool shell
#   make flow_r31    first Rev 3.1 attempt (config_r31.json): part of the _AG recipe, 83 slew / 10 cap at ss
#   make flow_r3     Rev 3 (A + B, config_r3.json): best with OpenLane 2, not with LibreLane 3
#   make flow_bonly  Rev 3 with only B (config_r3_bonly.json = the Rev 2 layout config), for comparison
#   make flow_o85    Rev 3.1: PnR at 8.5 ns + DELAY 2 + util 50, signoff at 10 ns (config_r3_o85.json)
#   make slew_margin Rev 3: pins above 100/90/80/70 % of the slew and cap limits at ss (RUN=runs/<tag>)
# Tool paths: LIB / LIBDIR / PDK_ROOT / YOSYS / STA can be set on the command line.
# =============================================================================
PDK_ROOT ?= $(firstword $(wildcard /opt/pdk/share/pdk $(HOME)/.ciel))
ifeq ($(origin LIBDIR),undefined)
LIBDIR := $(wildcard $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/lib)
ifeq ($(LIBDIR),)
LIBDIR := $(patsubst %/,%,$(dir $(firstword $(shell find -L $(PDK_ROOT) -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null))))
endif
endif
LIB      ?= $(LIBDIR)/sky130_fd_sc_hd__tt_025C_1v80.lib
YOSYS    ?= $(if $(shell command -v yowasp-yosys),yowasp-yosys,yosys)
STA      ?= $(if $(shell command -v sta),sta,openroad)
CXX      ?= g++
export PDK_ROOT LIBDIR LIB YOSYS STA
SOC_SRC  := $(filter-out src/prog_rom.v src/risc8_soc_top.v,$(wildcard src/*.v))

.PHONY: rom sim unit regress exp waves pynq_sim cosim test_all synth sta sta_fmax sta_repair lec gls \
        flow flow_closure flow_regdone flow_antenna synth_regdone summary corners png fpga_check vivado check_env clean \
        exp_waves schematic axi_waves systest formal flow_final gls_sdf power_vcd fanout shot proof

rom:
	python3 scripts/asm8.py programs/p5_main.asm src/prog_rom.v fpga/firmware.mem
sim:
	bash scripts/run_sim.sh
unit:
	bash scripts/run_unit.sh
regress:
	bash scripts/run_regression.sh
exp:
	bash scripts/run_experiments.sh
waves: sim axi_waves exp_waves
	python3 scripts/make_gtkw.py && bash scripts/shot_waves.sh
shot:
	bash scripts/shot_waves.sh $(VIEW)
proof:
	bash scripts/collect_proof.sh $(RUN)
pynq_sim:
	mkdir -p sim && iverilog -g2005 -Wall -Isrc -o sim/pq.out tb/tb_pynq_core.v tb/amba_checker.v fpga/p5_pynq_core.v $(SOC_SRC) && cd sim && vvp -n pq.out
cosim:
	python3 python/test_cosim.py
test_all:
	@$(MAKE) -s sim      2>&1 | grep -E "^(PASS|TEST FAILED)" | sed "s/^/sim:      /"
	@$(MAKE) -s unit     2>&1 | grep -E "^(PASS|TEST FAILED)" | sed "s/^/unit:     /"
	@$(MAKE) -s regress  2>&1 | grep -E "(PASS|FAILED)"        | sed "s/^/regress:  /"
	@$(MAKE) -s pynq_sim 2>&1 | grep -E "^(PASS|TEST FAILED)" | sed "s/^/pynq_sim: /"
	@$(MAKE) -s cosim    2>&1 | grep -E "^(PASS|TEST FAILED)" | sed "s/^/cosim:    /"
synth:
	bash scripts/run_synth.sh
sta:
	bash scripts/run_sta.sh
sta_fmax:
	bash scripts/run_sta_fmax.sh
sta_repair:
	bash scripts/run_sta_repair.sh
lec:
	bash scripts/run_lec.sh
gls:
	bash scripts/run_gls.sh
TAG ?= run_$(shell date +%m%d_%H%M)
flow:
	bash scripts/run_flow.sh $(TAG)
flow_closure:
	CONFIG=config_closure.json bash scripts/run_flow.sh $(TAG)
flow_regdone:
	CONFIG=config_regdone.json bash scripts/run_flow.sh $(TAG)
flow_antenna:
	CONFIG=config_antenna.json bash scripts/run_flow.sh $(TAG)
synth_regdone:
	DEFINES=-DREG_DONE SUFFIX=_regdone bash scripts/run_synth.sh
scripts/signoff_summary: scripts/signoff_summary.cpp
	$(CXX) -std=c++17 -O2 -o $@ $<
summary: scripts/signoff_summary
	./scripts/signoff_summary $(RUN) || true
skew:
	bash scripts/run_clock_skew.sh $(RUN) $(SKEW_CORNER)
derate:
	bash scripts/run_sta_derate.sh $(RUN) $(DERATE_PCT)
corners:
	python3 scripts/corner_table.py $(RUN) 10
png:
	@R=$(RUN); G=$$R/final/gds/risc8_soc_top.gds; mkdir -p layout; \
	QT_QPA_PLATFORM=offscreen klayout -b -r scripts/gds_to_png.py -rd gds=$$G -rd png=layout/layout_$$(basename $$R).png
fpga_check:
	bash scripts/fpga_check.sh
vivado:
	vivado -mode batch -source fpga/build_pynq.tcl
check_env:
	@echo "PDK_ROOT = $(PDK_ROOT)"; echo "LIB      = $(LIB)"; test -f "$(LIB)" && echo "           (liberty file found)" || echo "           (liberty file NOT found)"
	@echo "YOSYS    = $(YOSYS)"; $(YOSYS) -V 2>/dev/null | head -1
	@echo "STA      = $(STA)"; command -v $(STA) || echo "           (sta NOT found)"
	@for t in iverilog vvp verilator klayout gtkwave python3; do printf "%-9s= " $$t; command -v $$t || echo "NOT found"; done
	@printf "flow     = "; if [ -x /opt/ol/bin/openlane ]; then echo "OpenLane 2 (/opt/ol)"; elif command -v librelane >/dev/null && command -v openroad >/dev/null; then echo "LibreLane (tool shell)"; elif command -v librelane >/dev/null; then echo "LibreLane --dockerized (venv)"; else echo "NOT found (source ~/ll-venv/bin/activate)"; fi
RUN    ?= runs/$(shell ls -t runs 2>/dev/null | head -1)
CORNER ?= nom_tt_025C_1v80
PERIOD ?= 10
SKEW_CORNER ?= tt
DERATE_PCT ?= 5
exp_waves:
	bash scripts/run_exp_waves.sh $(EXPS)
schematic:
	bash scripts/make_schematic.sh $(MODS)
axi_waves:
	mkdir -p sim waves && iverilog -g2005 -Isrc -DNO_VCD -DAXI_VCD -o sim/soc_axi.out tb/tb_soc.v tb/amba_checker.v src/*.v 2>&1 | grep -v timescale || true
	cd sim && vvp -n soc_axi.out | grep -E "^(PASS|FAIL|ERROR)"
	python3 scripts/asm8.py programs/p5_systest.asm sim/systest.mem > /dev/null && \
	iverilog -g2005 -Isrc -DAXI_VCD -o sim/systest_axi.out tb/tb_systest.v tb/amba_checker.v $(SOC_SRC) && cd sim && vvp -n systest_axi.out | grep -E "^(PASS|FAIL|ERROR)"
	python3 scripts/make_axi_gtkw.py
	@echo "open: gtkwave sim/tb_soc_axi.vcd waves/p5_07_axi_full.gtkw &"
	@echo "      gtkwave sim/tb_systest.vcd waves/p5_08_axi_dma_err.gtkw &"
systest:
	mkdir -p sim && python3 scripts/asm8.py programs/p5_systest.asm sim/systest.mem > /dev/null && \
	iverilog -g2005 -Isrc -o sim/systest.out tb/tb_systest.v tb/amba_checker.v $(SOC_SRC) && cd sim && vvp -n systest.out
formal:
	bash scripts/run_formal.sh
flow_final:
	bash scripts/run_flow.sh $(TAG)
flow_r33:
	CONFIG=config_r33.json bash scripts/run_flow.sh $(TAG)
flow_r32:
	CONFIG=config_r32.json bash scripts/run_flow.sh $(TAG)
flow_r34:
	CONFIG=config_r34.json bash scripts/run_flow.sh $(TAG)
flow_r35:
	CONFIG=config_r35.json bash scripts/run_flow.sh $(TAG)
flow_r36:
	CONFIG=config_r36.json bash scripts/run_flow.sh $(TAG)
flow_r37:
	CONFIG=config_r37.json bash scripts/run_flow.sh $(TAG)
flow_r33b:
	CONFIG=config_r33b.json bash scripts/run_flow.sh $(TAG)
flow_r31:
	CONFIG=config_r31.json bash scripts/run_flow.sh $(TAG)
flow_r3:
	CONFIG=config_r3.json bash scripts/run_flow.sh $(TAG)
flow_bonly:
	CONFIG=config_r3_bonly.json bash scripts/run_flow.sh $(TAG)
flow_o85:
	CONFIG=config_r3_o85.json bash scripts/run_flow.sh $(TAG)
slew_margin:
	bash scripts/run_slew_margin.sh $(RUN) ss
gls_sdf:
	bash scripts/run_gls_sdf.sh $(RUN) $(CORNER) $(PERIOD)
power_vcd:
	bash scripts/run_power_vcd.sh $(RUN) && bash scripts/run_power_vcd.sh $(RUN) 1300 1500 on
fanout:
	python3 scripts/fanout_check.py $(RUN)
clean:
	rm -rf sim results scripts/signoff_summary
