# =============================================================================
# Makefile: Phase 4, RISC-8 + UART ASIC (sky130)   Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
#   make rom        assemble programs/boot_echo_irq.asm into src/prog_rom.v
#   make rom_poll   same with the polling firmware programs/boot_echo.asm
#   make sim        course testbench (tb_risc8_uart.v), RTL
#   make sim_jitter course testbench with a jittery clock (D45)
#   make sim_rst    reset synchronizer testbench
#   make sim_cpu    cpu_top alone with a bus-level UART model
#   make sim_all    the 6 P4 testbenches, one PASS / FAILED line each
#   make sim_p3     Phase 3 regression (9 testbenches) on the modified CPU
#   make sim_uart   UART unit testbench (directed, random, baud sweep)
#   make sim_basys3 Basys 3 board wrapper at 100 MHz, 115200 baud
#   make sim_irq    chip-level interrupt and WFI testbench
#   make cpi        CPI of the pipeline on bench/bench.asm
#   make mutation   mutation testing of the UART testbench (about 10 min)
#   make synth      Yosys synthesis to sky130_fd_sc_hd
#   make sta        course pre-layout STA (tt)
#   make sta_fmax   pre-layout STA at tt / ss / ff with Fmax
#   make sta_jitter clock uncertainty sweep in STA (D45)
#   make lec        Yosys equivalence check RTL vs netlist
#   make gls        gate-level simulation of the netlist (1736 clocks per bit)
#   make flow       RTL to GDS (run tag run_MMDD_HHMM, or make flow TAG=name)
#   make summary    signoff table of the last run
#   make corners    timing by corner with Fmax for the last run
#   make png        layout/layout_<run>.png from the last run's GDS (KLayout)
#   make check_env  show which tools and PDK the Makefile will use
# Tool paths: LIB / LIBDIR / PDK_ROOT / YOSYS / STA can be set on the command line.
# =============================================================================
# PDK: the conda one from scripts/setup_tools_wsl.sh, else the LibreLane one
PDK_ROOT ?= $(firstword $(wildcard /opt/pdk/share/pdk $(HOME)/.ciel))
LIBDIR   ?= $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/lib
LIB      ?= $(LIBDIR)/sky130_fd_sc_hd__tt_025C_1v80.lib
# Yosys: yowasp-yosys 0.71 (pip) gives the published numbers, else any yosys
YOSYS    ?= $(if $(shell command -v yowasp-yosys),yowasp-yosys,yosys)
STA      ?= $(if $(shell command -v sta),sta,openroad)
CXX      ?= g++
export PDK_ROOT LIBDIR LIB YOSYS STA

cpi:
	mkdir -p sim && python3 scripts/asm8.py bench/bench.asm sim/bench.mem && iverilog -g2005 -Iphase3_regression/rtl/cpu -o sim/bench.out bench/tb_bench.v phase3_regression/rtl/cpu/*.v && cd sim && vvp -n bench.out

.PHONY: sim_jitter sta_jitter png sim_rst sim_cpu sim_all sim_p3 sim_basys3 cpi rom rom_poll sim sim_uart sim_irq mutation synth sta sta_fmax lec gls flow summary corners check_env clean

rom:
	python3 scripts/asm8.py programs/boot_echo_irq.asm src/prog_rom.v && mv src/prog_rom.lst programs/boot_echo_irq.lst
rom_poll:
	python3 scripts/asm8.py programs/boot_echo.asm src/prog_rom.v && mv src/prog_rom.lst programs/boot_echo.lst
sim:
	bash scripts/run_sim.sh
sim_jitter:
	bash scripts/run_sim_jitter.sh
sim_uart:
	mkdir -p sim && iverilog -g2005 -Wall -Isrc -o sim/tb_uart.out tb/tb_uart8_cpu_if.v src/uart8_cpu_if.v src/uart_tx.v src/uart_rx.v && cd sim && vvp -n tb_uart.out
sim_basys3:
	mkdir -p sim && iverilog -g2005 -Wall -Isrc -o sim/tb_basys3.out tb/tb_basys3.v fpga/risc8_uart_basys3.v src/*.v && cd sim && vvp -n tb_basys3.out
sim_rst:
	mkdir -p sim && iverilog -g2005 -Wall -o sim/tb_rst.out tb/tb_reset_sync.v src/reset_sync.v && cd sim && vvp -n tb_rst.out
sim_cpu:
	mkdir -p sim && iverilog -g2005 -Wall -Isrc -o sim/tb_cpu.out tb/tb_cpu_top.v $(filter-out src/risc8_uart_top.v src/uart8_cpu_if.v src/uart_tx.v src/uart_rx.v src/reset_sync.v,$(wildcard src/*.v)) && cd sim && vvp -n tb_cpu.out
sim_p3:
	sh phase3_regression/scripts/run_all.sh
sim_all:
	@for t in sim_rst sim_uart sim_cpu sim sim_irq sim_basys3; do $(MAKE) -s $$t 2>&1 | grep -E "^(PASS|FAILED|TEST PASSED|TEST FAILED)" | sed "s/^/$$t: /"; done
sim_irq:
	mkdir -p sim && iverilog -g2005 -Wall -Isrc -o sim/tb_irq.out tb/tb_risc8_uart_irq.v src/*.v && cd sim && vvp -n tb_irq.out
mutation:
	python3 scripts/mutation_uart.py
synth:
	bash scripts/run_synth.sh
sta:
	bash scripts/run_sta.sh
sta_jitter:
	bash scripts/run_sta_jitter.sh
sta_fmax:
	bash scripts/run_sta_fmax.sh
lec:
	bash scripts/run_lec.sh
gls:
	bash scripts/run_gls.sh
TAG ?= run_$(shell date +%m%d_%H%M)
flow:
	bash scripts/run_flow.sh $(TAG)
scripts/signoff_summary: scripts/signoff_summary.cpp
	$(CXX) -std=c++17 -O2 -o $@ $<
summary: scripts/signoff_summary
	./scripts/signoff_summary
corners:
	python3 scripts/corner_table.py runs/$$(ls -t runs | head -1)
png:
	@R=$$(ls -td runs/*/ | head -1); G=$${R}final/gds/risc8_uart_top.gds; mkdir -p layout; \
	QT_QPA_PLATFORM=offscreen klayout -b -r scripts/gds_to_png.py -rd gds=$$G -rd png=layout/layout_$$(basename $$R).png
check_env:
	@echo "PDK_ROOT = $(PDK_ROOT)"; echo "LIB      = $(LIB)"; test -f "$(LIB)" && echo "           (liberty file found)" || echo "           (liberty file NOT found)"
	@echo "YOSYS    = $(YOSYS)"; $(YOSYS) -V 2>/dev/null | head -1
	@echo "STA      = $(STA)"; command -v $(STA) || echo "           (sta NOT found)"
	@for t in iverilog vvp verilator klayout; do printf "%-9s= " $$t; command -v $$t || echo "NOT found"; done
	@printf "flow     = "; if [ -x /opt/ol/bin/openlane ]; then echo "OpenLane 2 (/opt/ol)"; elif command -v librelane >/dev/null && command -v openroad >/dev/null; then echo "LibreLane (tool shell)"; elif command -v librelane >/dev/null; then echo "LibreLane --dockerized (venv)"; else echo "NOT found (source ~/ll-venv/bin/activate)"; fi
	@printf "docker   = "; command -v docker || echo "NOT found"
clean:
	rm -rf sim results scripts/signoff_summary
