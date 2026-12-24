#!/usr/bin/env bash
# =============================================================================
# netlist_equiv.sh: equivalence of two gate netlists of the same run (Rev 3)
# Author : Vu Quoc Anh (SE203519)
# Usage  : bash scripts/netlist_equiv.sh <netlist A> <netlist B>
#          e.g. runs/<tag>/30-openroad-cts/risc8_soc_top.nl.v and
#               runs/<tag>/final/nl/risc8_soc_top.nl.v
# Why    : the resizer may only add buffers and change cell sizes. A change of
#          logic (OpenROAD 2023-07 swapped the inputs A_N and B of and2b cells)
#          is invisible to LVS, so this check compares the netlists before
#          and after the resizer. Flip-flops keep their names, which pairs them.
# Output : sim/netlist_equiv.txt, last line "Equivalence successfully proven!"
#          or a list of unproven points (cell pins named as in the netlists)
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
A=${1:?usage: netlist_equiv.sh <netlist A> <netlist B>}
B=${2:?usage: netlist_equiv.sh <netlist A> <netlist B>}
PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
LIB=${LIB:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}
[ -f "$LIB" ] || LIB=/opt/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
YOSYS=${YOSYS:-yosys}
mkdir -p sim
CELLS='sky130_(fd|ef)_sc_hd__(tapvpwrvgnd|fill|decap|diode)_[0-9]+ '
grep -v -E "$CELLS" "$A" > sim/neq_a.v
grep -v -E "$CELLS" "$B" > sim/neq_b.v
YS=$(mktemp -p . .yosys_XXXXXX.ys)
trap 'rm -f "$YS"' EXIT
cat > "$YS" <<EOF_YS
read_liberty -ignore_miss_func $LIB
read_verilog -overwrite scripts/lec_icg_model.v
read_verilog sim/neq_a.v
hierarchy -top risc8_soc_top
flatten; opt_clean; splitnets
rename risc8_soc_top gold
design -stash gold
read_liberty -ignore_miss_func $LIB
read_verilog -overwrite scripts/lec_icg_model.v
read_verilog sim/neq_b.v
hierarchy -top risc8_soc_top
flatten; opt_clean; splitnets
rename risc8_soc_top gate
design -stash gate
design -copy-from gold -as gold gold
design -copy-from gate -as gate gate
async2sync
equiv_make gold gate equiv
hierarchy -top equiv
equiv_simple -seq 2
tee -o sim/netlist_equiv.txt equiv_status
EOF_YS
$YOSYS -q -s "$YS" > /dev/null 2>&1
tail -n 3 sim/netlist_equiv.txt
