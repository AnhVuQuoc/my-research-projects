#!/usr/bin/env bash
# =============================================================================
# run_lec.sh: Logical Equivalence Check, RTL vs synthesized netlist (Phase 5)
# Author : Vu Quoc Anh (SE203519), course Part N (simplemap + opt on the RTL side)
# -----------------------------------------------------------------------------
# Proves that results/risc8_soc_top.synth.v does exactly what the RTL does.
# Run INSIDE the LibreLane container after scripts/run_synth.sh:
#     bash scripts/run_lec.sh
# Result: "LEC PASSED" (all signals proven equal) or "LEC FAILED".
# Log:    reports/lec.log
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."

PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
LIB=${LIB:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}
# ciel may keep the PDK only under ~/.ciel/ciel/sky130/versions/<hash>/: search
[ -f "$LIB" ] || LIB=$(find -L "$PDK_ROOT" -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null | head -1)
YOSYS=${YOSYS:-yosys}
NETLIST=${NETLIST:-results/risc8_soc_top.synth.v}   # Rev 2: NETLIST=runs/<tag>/final/nl/risc8_soc_top.nl.v

[ -f "$NETLIST" ] || { echo "ERROR: run scripts/run_synth.sh first"; exit 1; }
[ -f "$LIB" ]     || { echo "ERROR: liberty file not found: $LIB"; exit 1; }
mkdir -p reports
SRC=$(ls src/*.v | tr '\n' ' ')
# Rev 2: a routed netlist also holds tap, fill and decap cells (no logic, not in
# the liberty file): a copy without them is compared
mkdir -p sim
grep -v -E 'sky130_(fd|ef)_sc_hd__(tapvpwrvgnd|fill|decap)_[0-9]+ ' "$NETLIST" > sim/lec_gate.v
NETLIST=sim/lec_gate.v

# Rev 2: the Yosys script goes in a .ys file instead of -p "...": some Yosys
# builds (0.52) mis-parse # comments inside -p and run comment text as commands
YS=$(mktemp -p . .yosys_XXXXXX.ys)   # inside the project: yowasp-yosys cannot read /tmp
trap 'rm -f "$YS"' EXIT
cat > "$YS" <<EOF_YS
    # ---- GOLD design: the RTL ----
    # Rev 2: SKY130 = the RTL clock gate is the same ICG cell as in the
    # netlist; the cell is a black box on both sides (same pins, same place)
    read_liberty -lib $LIB
    read_verilog -Isrc -DSKY130 $SRC
    read_verilog -overwrite scripts/lec_icg_model.v
    prep -flatten -top risc8_soc_top
    memory -nomap; memory_map
    # course Part N: split multi-bit flip-flops into single bits and merge
    # constant / duplicate ones as synthesis does (the bus copies one byte to
    # 4 lanes), so every RTL flip-flop has a partner in the netlist
    simplemap
    opt
    opt_clean; splitnets
    rename risc8_soc_top gold
    design -stash gold

    # ---- GATE design: the Sky130 netlist (cells read with their logic) ----
    read_liberty -ignore_miss_func $LIB
    read_verilog -overwrite scripts/lec_icg_model.v
    read_verilog $NETLIST
    hierarchy -top risc8_soc_top
    flatten
    opt_clean; splitnets
    rename risc8_soc_top gate
    design -stash gate

    # ---- compare ----
    design -copy-from gold -as gold gold
    design -copy-from gate -as gate gate
    async2sync
    equiv_make gold gate equiv
    hierarchy -top equiv
    equiv_simple -seq 5
    equiv_induct -seq 5
    tee -o reports/lec_status.txt equiv_status
    equiv_status -assert
EOF_YS
$YOSYS -q -l reports/lec.log -s "$YS"
if [ $? -eq 0 ]; then
    echo "LEC PASSED  (see reports/lec_status.txt)"
else
    echo "LEC FAILED  (see reports/lec_status.txt and reports/lec.log)"
    exit 1
fi
