#!/usr/bin/env bash
# =============================================================================
# run_sta_fmax.sh: pre-layout STA at tt, ss and ff (Phase 5, Vu Quoc Anh, SE203519)
# Usage : bash scripts/run_sta_fmax.sh [netlist] [sdc]
# Output: reports/sta_fmax_<corner>.rpt and a summary table on stdout
# env   : LIBDIR (sky130_fd_sc_hd/lib folder), STA (OpenSTA binary)
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
export LIBDIR=${LIBDIR:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib}
[ -d "$LIBDIR" ] || LIBDIR=$(dirname "$(find -L "$PDK_ROOT" -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null | head -1)")
[ -f "$LIBDIR/sky130_fd_sc_hd__tt_025C_1v80.lib" ] || LIBDIR=/opt/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib   # OpenLane 2 setup
export NETLIST=${1:-results/risc8_soc_top.synth.v}
export SDC=${2:-constraints/risc8_soc.sdc}
STA=${STA:-sta}
command -v "$STA" >/dev/null 2>&1 || STA=openroad    # tool shell without 'sta'
mkdir -p reports
for pair in tt:tt_025C_1v80 ss:ss_100C_1v60 ff:ff_n40C_1v95; do
    export CORNER=${pair%%:*}
    export LIB=$LIBDIR/sky130_fd_sc_hd__${pair#*:}.lib
    $STA -no_splash -exit scripts/sta_fmax.tcl > reports/sta_fmax_$CORNER.rpt 2>&1
    while IFS= read -r line; do if [[ $line == RESULT* ]]; then printf '%s\n' "$line"; fi; done < reports/sta_fmax_$CORNER.rpt   # no grep in the container
done
