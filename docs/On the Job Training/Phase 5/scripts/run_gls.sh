#!/usr/bin/env bash
# =============================================================================
# run_gls.sh  -  gate-level simulation of a Sky130 netlist
# -----------------------------------------------------------------------------
#     bash scripts/run_gls.sh                                  # synthesis netlist
#     bash scripts/run_gls.sh runs/<run>/final/nl/risc8_soc_top.nl.v   # after PnR
#
# Yosys reads the Sky130 cells with their logic from the liberty file and
# writes one flat Verilog model; Icarus then runs the same testbench at the
# real baud rate (868 clocks per bit at 100 MHz). Takes a few minutes.
# Phase 5: the testbench runs checks 1 to 5 and 7 at gate level (no internal
# signals in a netlist, so no bus checkers).
# Expected last line: TEST PASSED
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

NETLIST=${1:-results/risc8_soc_top.synth.v}
PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
LIB=${LIB:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}
# ciel may keep the PDK only under ~/.ciel/ciel/sky130/versions/<hash>/: search
[ -f "$LIB" ] || LIB=$(find -L "$PDK_ROOT" -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null | head -1)
YOSYS=${YOSYS:-yosys}

[ -f "$NETLIST" ] || { echo "ERROR: netlist not found: $NETLIST"; exit 1; }
[ -f "$LIB" ]     || { echo "ERROR: liberty file not found: $LIB"; exit 1; }
mkdir -p sim

$YOSYS -q -p "
    read_liberty -ignore_miss_func $LIB
    read_verilog $NETLIST
    hierarchy -top risc8_soc_top
    flatten
    opt_clean
    write_verilog -noattr sim/gate_flat.v
"
# Rev 2: the ICG cell has no function in the liberty file, so its model is added
iverilog -g2005 -DGATE_LEVEL -DNO_VCD ${DEFINES:-} -o sim/gls_sim.out tb/tb_soc.v sim/gate_flat.v scripts/gls_icg_model.v
cd sim && vvp -n gls_sim.out
