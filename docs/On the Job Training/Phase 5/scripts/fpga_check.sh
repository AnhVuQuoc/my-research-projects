#!/usr/bin/env bash
# =============================================================================
# File    : scripts/fpga_check.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Without Vivado: Yosys synth_xilinx (7-series) of the PYNQ-Z2 block
#           p5_pynq_core, to check that it synthesizes for an FPGA and to
#           estimate LUT / FF / RAM use. Vivado gives the real numbers and the
#           timing (fpga/build_pynq.tcl).
# Output  : reports/fpga_yosys_stat.txt
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
YOSYS=${YOSYS:-yosys}
mkdir -p reports
SRC=$(ls src/*.v | grep -v -e prog_rom.v -e risc8_soc_top.v | tr '\n' ' ')
$YOSYS -q -l reports/fpga_yosys.log -p "
    read_verilog -Isrc -DNO_CLOCK_GATE $SRC fpga/p5_pynq_core.v
    chparam -set MEM_FILE \"fpga/firmware.mem\" p5_pynq_core
    synth_xilinx -family xc7 -top p5_pynq_core -flatten
    tee -o reports/fpga_yosys_stat.txt stat
"
grep -E "cells|LUT[1-6]|FD[CPRSE]+|RAM|SRL|CARRY4|MUXF" reports/fpga_yosys_stat.txt | sed 's/^ *//'
