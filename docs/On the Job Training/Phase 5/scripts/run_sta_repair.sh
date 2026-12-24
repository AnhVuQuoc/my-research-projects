#!/usr/bin/env bash
# =============================================================================
# run_sta_repair.sh: run scripts/sta_repair.tcl (LibreLane tool shell)
# Author : Vu Quoc Anh (SE203519), Phase 4 script reused for Phase 5
# Report : reports/sta_repair.rpt
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
PDK_ROOT=${PDK_ROOT:-$HOME/.ciel}
export LIB=${LIB:-$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}
[ -f "$LIB" ] || LIB=$(find -L "$PDK_ROOT" -path '*sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib' 2>/dev/null | head -1)
REF=$(dirname "$(dirname "$LIB")")
export TLEF=$REF/techlef/sky130_fd_sc_hd__nom.tlef
export CLEF=$REF/lef/sky130_fd_sc_hd.lef
[ -f results/risc8_soc_top.synth.v ] || { echo "ERROR: run scripts/run_synth.sh first"; exit 1; }
for f in "$LIB" "$TLEF" "$CLEF"; do [ -f "$f" ] || { echo "ERROR: not found: $f"; exit 1; }; done
command -v openroad >/dev/null || { echo "ERROR: openroad not found (run inside librelane --dockerized)"; exit 1; }
mkdir -p reports
openroad -no_splash -exit scripts/sta_repair.tcl > reports/sta_repair.rpt 2>&1 || true
# print from the summary on, with bash only (the LibreLane container has no sed)
show=0
while IFS= read -r line; do
    if [[ $line == *"WHY STA BEFORE LAYOUT"* ]]; then show=1; fi
    if [ $show -eq 1 ]; then printf '%s\n' "$line"; fi
done < reports/sta_repair.rpt
