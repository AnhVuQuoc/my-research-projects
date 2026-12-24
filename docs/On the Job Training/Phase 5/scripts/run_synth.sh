#!/usr/bin/env bash
# =============================================================================
# run_synth.sh: Yosys synthesis of the P5 chip to Sky130 standard cells
# Author : Vu Quoc Anh (SE203519), course script (P5 Lab Manual, Part L)
#          plus the PDK search of Phase 4. Ports stay buses (no -ports): the
#          SDC names gpio_in[*], adc_dac[*] and the testbench connects buses.
# -----------------------------------------------------------------------------
# Run INSIDE the LibreLane container, from the project folder:
#     librelane --dockerized
#     cd ~/p5-risc8-axi-soc
#     bash scripts/run_synth.sh
#
# Outputs:
#     results/risc8_soc_top$SUFFIX.synth.v   gate-level netlist (Sky130 cells)
#     reports/synth_stat$SUFFIX.txt           cell count + area
#     reports/synth$SUFFIX.log                full Yosys log
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
LIB=${LIB:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}
# ciel may keep the PDK only under ~/.ciel/ciel/sky130/versions/<hash>/: search
[ -f "$LIB" ] || LIB=$(find -L "$PDK_ROOT" -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null | head -1)
YOSYS=${YOSYS:-yosys}

if [ ! -f "$LIB" ]; then
    echo "ERROR: liberty file not found: $LIB"
    echo "Run 'librelane --dockerized --smoke-test' once to download the PDK,"
    echo "or set LIB=/path/to/sky130_fd_sc_hd__tt_025C_1v80.lib"
    exit 1
fi

mkdir -p results reports
# P5: DEFINES="-DREG_DONE" SUFFIX=_regdone bash scripts/run_synth.sh  -> a variant netlist
DEFINES=${DEFINES:--DSKY130}                   # Rev 2: SKY130 = the ICG cell in clock_gate.v
SUFFIX=${SUFFIX:-}
SRC=$(ls src/*.v | tr '\n' ' ')

# Rev 2: the Yosys script goes in a .ys file instead of -p "...": some Yosys
# builds (0.52) mis-parse # comments inside -p and run comment text as commands
YS=$(mktemp -p . .yosys_XXXXXX.ys)   # inside the project: yowasp-yosys cannot read /tmp
trap 'rm -f "$YS"' EXIT
cat > "$YS" <<EOF_YS
    # 1. read the Sky130 cell list (as black boxes) and the RTL
    read_liberty -lib $LIB
    read_verilog -Isrc $DEFINES $SRC

    # 2. generic synthesis (flatten = one netlist for the whole chip)
    #    -nofsm keeps the FSM state encoding exactly as written in the RTL,
    #    so every register in the netlist matches the RTL for LEC (Part N)
    synth -top risc8_soc_top -flatten -nofsm

    # 3. map flip-flops to Sky130 flip-flop cells
    dfflibmap -liberty $LIB -dont_use *lpflow* -dont_use *probe*

    # 4. map logic to Sky130 gates, aiming for a 10 ns (100 MHz) clock
    #    (low-power isolation and probe cells are not for normal logic)
    abc -D 10000 -liberty $LIB -dont_use *lpflow* -dont_use *probe* -showtmp

    # 5. constant 0/1 cells, clean up
    hilomap -singleton -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
    splitnets
    opt_clean -purge

    # 6. reports + netlist
    tee -o reports/synth_stat$SUFFIX.txt stat -liberty $LIB
    tee -o reports/synth_check$SUFFIX.txt check -assert
    write_verilog -noattr -noexpr -nohex -nodec results/risc8_soc_top$SUFFIX.synth.v
EOF_YS
$YOSYS -l reports/synth$SUFFIX.log -s "$YS"

echo "Synthesis done."
echo "  Netlist : results/risc8_soc_top$SUFFIX.synth.v"
echo "  Report  : reports/synth_stat$SUFFIX.txt"
grep -E "Number of cells|Chip area" reports/synth_stat$SUFFIX.txt || true
