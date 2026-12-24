#!/usr/bin/env bash
# =============================================================================
# run_power_vcd.sh: activity-based power of the routed chip (Rev 2)
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# 1. SDF gate-level simulation of tb_soc (scripts/run_gls_sdf.sh, tt corner)
#    that dumps every net of the chip to a VCD file in a time window.
# 2. OpenSTA reads the routed netlist, the SPEF parasitics and that VCD, and
#    reports the power of the real firmware workload (not a guessed 10 %
#    toggle rate as in the OpenLane power metric).
# Run twice to measure the clock gate: once as built, once with the gate held
# open (CG=on: force on the GATE pin of the ICG cell = the same chip without
# clock gating). Same netlist, same window, so the difference is the saving.
#
# Usage : bash scripts/run_power_vcd.sh runs/<tag> [t0_us] [t1_us] [CG=on]
# Output: reports/power_vcd_<tag>[_cgon].rpt
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
RUN=${1:?usage: run_power_vcd.sh runs/<tag> [t0_us] [t1_us] [on]}
T0=${2:-1300}
T1=${3:-1500}
CG=${4:-}
TAG=$(basename "$RUN")
SUF=""; EXTRA=""
NL=$RUN/final/nl/risc8_soc_top.nl.v
SIMNL=$NL
mkdir -p sim/gls_sdf
if [ "$CG" = "on" ]; then
    SUF="_cgon"
    # the same netlist with GATE of the ICG cell tied to 1 (simulation copy only)
    SIMNL=sim/gls_sdf/${TAG}_cgon_nl.v
    python3 - "$NL" "$SIMNL" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
# Rev 3: two ICG cells (u_cg = CPU gate, u_cg_aon = always on): take the CPU one
ms = list(re.finditer(r'sky130_fd_sc_hd__dlclkp_\d+\s+(\S+)\s*\((.*?)\);', t, re.S))
ms = [x for x in ms if 'u_cg_aon' not in x.group(1)] or ms
m = ms[0]
body = re.sub(r'\.GATE\s*\([^)]*\)', ".GATE(1'b1)", m.group(2))
open(sys.argv[2], 'w').write(t[:m.start(2)] + body + t[m.end(2):])
PY
fi
VCD=sim/gls_sdf/${TAG}${SUF}.vcd
NL=$SIMNL GLS_SUFFIX=$SUF DEFINES="-DPOWER_VCD=\"$VCD\" -DPV_T0_US=$T0 -DPV_T1_US=$T1" \
    bash scripts/run_gls_sdf.sh "$RUN" nom_tt_025C_1v80 10 || true
ls -la "$VCD"

LIBDIR=${LIBDIR:-/opt/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib}
SPEF=$(ls "$RUN"/final/spef/nom/*.spef | head -1)
cat > sim/gls_sdf/power_${TAG}${SUF}.tcl <<EOF
read_liberty $LIBDIR/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog $NL
link_design risc8_soc_top
read_sdc constraints/risc8_soc.sdc
read_spef $SPEF
read_vcd -scope tb_soc/dut $VCD
report_power
EOF
mkdir -p reports
sta -no_splash -exit sim/gls_sdf/power_${TAG}${SUF}.tcl > reports/power_vcd_${TAG}${SUF}.rpt 2>&1 || true
grep -E "^(Group|Sequential|Combinational|Clock|Macro|Pad|Total)" reports/power_vcd_${TAG}${SUF}.rpt | head -8
echo "window ${T0}..${T1} us, CG=${CG:-as built}, report: reports/power_vcd_${TAG}${SUF}.rpt"
