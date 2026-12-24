#!/usr/bin/env bash
# =============================================================================
# run_gls_sdf.sh: post-layout gate-level simulation with SDF delays (Rev 2)
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# Runs tb_soc (GATE_LEVEL checks) on the routed netlist of one OpenLane run,
# with the cell and wire delays of one STA corner annotated from its SDF file.
#
# Usage : bash scripts/run_gls_sdf.sh runs/<tag> [corner] [period_ns]
#         corner    : nom_tt_025C_1v80 (default), nom_ss_100C_1v60, nom_ff_n40C_1v95, ...
#         period_ns : clock period of the testbench (default 10)
# Output: sim/gls_sdf/<tag>_<corner>_<period>.log, last line PASS or ERROR lines
#
# Three Icarus Verilog 12 limits and how this script handles them:
#   1. The Sky130 timing models route D and CLK through D_delayed and
#      CLK_delayed, nets that only $setuphold drives. Icarus does not drive
#      them (they stay z), so the flip-flops would output x. The script
#      makes a copy of the models where the *_delayed nets are the pins.
#   2. Icarus reads SDF numbers in the time unit of the design and drops the
#      fraction: 0.35 ns in a 1 ns design is 0. The copy of the models uses a
#      1 ps time unit, the SDF numbers are rewritten in ps, and tb_soc runs
#      with -DGLS_PS (1 ps time unit).
#   3. Icarus does not run timing checks ($setuphold, $width): a setup or hold
#      problem shows up only as a wrong value that the testbench checks catch.
#      Timing signoff stays with STA; this simulation proves that the routed
#      netlist, with its real delays, still runs the firmware.
# The cell lpflow_bleeder has a specify path to a supply in the PDK models;
# that line is removed in the copy (the cell is not used).
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
RUN=${1:?usage: run_gls_sdf.sh runs/<tag> [corner] [period_ns]}
CORNER=${2:-nom_tt_025C_1v80}
PERIOD=${3:-10}
PDK_ROOT=${PDK_ROOT:-/opt/pdk/share/pdk}
[ -d "$PDK_ROOT/sky130A" ] || PDK_ROOT=$HOME/.ciel
MODELS=$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/verilog
TAG=$(basename "$RUN")${GLS_SUFFIX:-}
NL=${NL:-$RUN/final/nl/risc8_soc_top.nl.v}       # NL=<file>: a modified copy (power study)
SDF=$(ls "$RUN"/final/sdf/"$CORNER"/*.sdf | head -1)
OUT=sim/gls_sdf
mkdir -p $OUT

# 1 + 2: cell models in ps, *_delayed nets replaced by the pins
if [ ! -f $OUT/hd_ps.v ] || [ $OUT/hd_ps.v -ot "$MODELS/sky130_fd_sc_hd.v" ]; then
    sed -e '/(SHORT => VPWR)/d' \
        -e '/^\s*wire\s\+[A-Za-z0-9_]*_delayed\s*;/d' \
        -e 's/\b\([A-Za-z0-9_]*\)_delayed\b/\1/g' \
        -e 's#^`timescale 1ns / 1ps#`timescale 1ps / 1ps#' \
        "$MODELS/sky130_fd_sc_hd.v" > $OUT/hd_ps.v
    sed -e 's#^`timescale 1ns / 1ps#`timescale 1ps / 1ps#' "$MODELS/primitives.v" > $OUT/prim_ps.v
fi

# 2: SDF numbers from ns to integer ps
python3 - "$SDF" "$OUT/${TAG}_${CORNER}.sdf" <<'EOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
num = re.compile(r'(?<![\w.])(-?\d+\.\d+|-?\d+)(?=[:)])')
def triple(m):
    return '(' + ':'.join('' if v == '' else str(round(float(v) * 1000)) for v in m.group(1).split(':')) + ')'
out = []
for line in open(src):
    if line.strip().startswith('(TIMESCALE'):
        out.append(line.replace('1ns', '1ps')); continue
    out.append(re.sub(r'\((-?[\d.]*:-?[\d.]*:-?[\d.]*)\)', triple, line))
open(dst, 'w').write(''.join(out))
EOF

# 3: netlist in ps. Icarus does not read an escaped dot in an SDF name
#    (u_soc\.u_cg\.u_icg): instance names with dots (the ICG cell and the
#    buffers of the gated clock tree) become u_soc__u_cg__u_icg in the copies
#    of the netlist and of the SDF, so their delays are annotated too.
python3 - "$NL" $OUT/${TAG}_nl_ps.v $OUT/${TAG}_${CORNER}.sdf <<'EOF'
import re, sys
nl, out, sdf = sys.argv[1], sys.argv[2], sys.argv[3]
inst = re.compile(r'^(\s*sky130_fd_sc_hd__\w+\s+)\\(\S+)(\s)', re.M)
t = inst.sub(lambda m: m.group(1) + m.group(2).replace('.', '__') + m.group(3), open(nl).read())
open(out, 'w').write('`timescale 1ps / 1ps\n' + t)
s = open(sdf).read().replace('\\.', '__')
open(sdf, 'w').write(s)
EOF
iverilog -g2005 -gspecify -DGATE_LEVEL -DGLS_PS -DNO_VCD -DCLK_NS=$PERIOD ${DEFINES:-} \
    -DSDF_FILE="\"$OUT/${TAG}_${CORNER}.sdf\"" -s tb_soc \
    -o $OUT/${TAG}_${CORNER}_${PERIOD}.vvp tb/tb_soc.v $OUT/${TAG}_nl_ps.v $OUT/prim_ps.v $OUT/hd_ps.v \
    2>&1 | grep -v -i "warning\|timescale" | head -20 || true
echo "SDF GLS: $TAG, corner $CORNER, clock $PERIOD ns, SDF $(basename "$SDF")"
vvp -n $OUT/${TAG}_${CORNER}_${PERIOD}.vvp > $OUT/${TAG}_${CORNER}_${PERIOD}.log 2>&1 || true
echo "SDF messages: $(grep -c "SDF" $OUT/${TAG}_${CORNER}_${PERIOD}.log || true)"
grep -E "^(PASS|ERROR)|uart_tx line|gpio_out =" $OUT/${TAG}_${CORNER}_${PERIOD}.log | head -20
grep -q "^PASS" $OUT/${TAG}_${CORNER}_${PERIOD}.log
