#!/usr/bin/env bash
# =============================================================================
# sta_corners_quick.sh: pre-layout STA (ideal clock) of one netlist at tt, ss
#                       and ff, one RESULT line per corner.
# Author : Vu Quoc Anh (SE203519)
# Usage  : bash scripts/sta_corners_quick.sh <netlist.v> [sdc]
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
export LIBDIR=${LIBDIR:-/opt/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib}
export NETLIST=$1
export SDC=${2:-constraints/risc8_soc.sdc}
STA=${STA:-sta}
for pair in tt:tt_025C_1v80 ss:ss_100C_1v60 ff:ff_n40C_1v95; do
    export CORNER=${pair%%:*}
    export LIB=$LIBDIR/sky130_fd_sc_hd__${pair#*:}.lib
    $STA -no_splash -exit scripts/sta_fmax.tcl 2>&1 | grep '^RESULT'
done
