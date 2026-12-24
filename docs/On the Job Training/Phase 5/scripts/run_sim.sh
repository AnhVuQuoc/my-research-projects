#!/usr/bin/env bash
# =============================================================================
# File    : scripts/run_sim.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : RTL simulation of the whole chip (tb/tb_soc.v) with Icarus Verilog.
#           The firmware is assembled first, so src/prog_rom.v always matches
#           programs/p5_main.asm. Extra arguments are passed to iverilog,
#           e.g.  bash scripts/run_sim.sh -DNO_FORWARDING
# Output  : sim/tb_soc.log, waveform sim/tb_soc.vcd (gtkwave sim/tb_soc.vcd)
# Expect  : last line "PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519)"
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p sim
python3 scripts/asm8.py programs/p5_main.asm src/prog_rom.v fpga/firmware.mem
iverilog -g2005 -Wall -Isrc "$@" -o sim/soc.out tb/tb_soc.v tb/amba_checker.v src/*.v 2>&1 | grep -v "timescale" || true
cd sim && vvp -n soc.out | tee tb_soc.log | grep -v "uart_tx line .*A2="
grep -q "^PASS: tb_soc" tb_soc.log
