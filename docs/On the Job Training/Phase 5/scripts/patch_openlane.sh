#!/usr/bin/env bash
# =============================================================================
# patch_openlane.sh: make OpenLane 2.0.0b17 work with OpenROAD of July 2023
# (Phase 4, Vu Quoc Anh, SE203519)
# -----------------------------------------------------------------------------
# OpenLane 2.0.0b17 expects a newer OpenROAD than the newest conda build
# (litex-hub openroad 2.0_9990, July 2023). Two scripts call odb functions that
# build does not have, and the antenna check before detailed routing needs
# global route segments that it does not keep in the database. The patches:
#   1. antenna_check.tcl: check_antennas inside catch. Before detailed routing
#      it prints a note and goes on. After detailed routing it works normally,
#      so the signoff antenna check still runs.
#   2. disconnected_pins.py: dbITerm.getName() -> getMTerm().getName() when the
#      first one does not exist.
#   3. check_antenna_properties.py: dbMTerm.hasDiffArea() guarded. The step
#      itself is skipped by scripts/run_flow.sh (-S Odb.CheckDesignAntennaProperties).
# Safe to run twice: each patch is applied only if its old text is present.
# Usage: bash scripts/patch_openlane.sh [openlane package folder]
# =============================================================================
set -euo pipefail
PKG=${1:-$(/opt/ol/bin/python -I -c 'import openlane, os; print(os.path.dirname(openlane.__file__))')}
echo "OpenLane package: $PKG"

F1=$PKG/scripts/openroad/antenna_check.tcl
if grep -q '^check_antennas -verbose$' "$F1"; then
    sed -i 's/^check_antennas -verbose$/if { [catch {check_antennas -verbose} err] } { puts "check_antennas skipped before detailed routing (OpenROAD 2023-07 keeps no global-route segments in ODB): $err" }/' "$F1"
    echo "patched  $F1"
else
    echo "ok       $F1 (already patched)"
fi

F2=$PKG/scripts/odbpy/disconnected_pins.py
if grep -q 'self.ports\[terminal.getName()\]' "$F2"; then
    sed -i 's/self.ports\[terminal.getName()\]/self.ports[(terminal.getName() if hasattr(terminal, "getName") else terminal.getMTerm().getName())]/' "$F2"
    echo "patched  $F2"
else
    echo "ok       $F2 (already patched)"
fi

F3=$PKG/scripts/odbpy/check_antenna_properties.py
if grep -q 'has_diff_area = mterm.hasDiffArea()$' "$F3"; then
    sed -i 's/has_diff_area = mterm.hasDiffArea()$/has_diff_area = (mterm.hasDiffArea() if hasattr(mterm, "hasDiffArea") else True)  # OpenROAD 2023-07: no hasDiffArea()/' "$F3"
    echo "patched  $F3"
else
    echo "ok       $F3 (already patched)"
fi

# 4. (P5 Rev 2) cts.tcl: with P5_CTS_BALANCE_LEVELS=1 in the environment, CTS
#    gets -balance_levels: the tree of the clock that does NOT pass the clock
#    gate gets as many levels as the gated tree, so the ICG cell does not show
#    up as skew between the CPU flip-flops and the rest of the chip.
F4=$PKG/scripts/openroad/cts.tcl
if ! grep -q 'P5_CTS_BALANCE_LEVELS' "$F4"; then
    sed -i 's/^clock_tree_synthesis {\*}\$arg_list$/if { [info exists ::env(P5_CTS_BALANCE_LEVELS)] \&\& $::env(P5_CTS_BALANCE_LEVELS) } { lappend arg_list -balance_levels }\nclock_tree_synthesis {*}$arg_list/' "$F4"
    echo "patched  $F4"
else
    echo "ok       $F4 (already patched)"
fi

# 5. (P5 Rev 3) rsz_timing_postcts.tcl / rsz_timing_postgrt.tcl: repair_timing
#    gets -skip_pin_swap. OpenROAD 2023-07 swaps the inputs A_N and B of
#    sky130_fd_sc_hd__and2b_1 as if they were equal (X = !A_N & B is not
#    symmetric), which changes the logic: found in Rev 3 by GLS (stores wrote
#    the address instead of the data) and confirmed by a netlist equivalence
#    check between the post CTS and the post resizer netlists. LVS cannot see
#    it (layout and netlist agree). Set P5_PIN_SWAP=1 to allow pin swapping.
for F5 in $PKG/scripts/openroad/rsz_timing_postcts.tcl $PKG/scripts/openroad/rsz_timing_postgrt.tcl; do
    if ! grep -q 'P5_PIN_SWAP' "$F5"; then
        python3 - "$F5" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
guard = ('set p5_ps [list -skip_pin_swap]\n'
         'if { [info exists ::env(P5_PIN_SWAP)] && $::env(P5_PIN_SWAP) } { set p5_ps [list] }  ;# P5_PIN_SWAP\n')
t = t.replace('repair_timing -setup \\\n', guard + 'repair_timing -setup {*}$p5_ps \\\n', 1)
t = t.replace('repair_timing {*}$arg_list', 'repair_timing {*}$arg_list {*}$p5_ps')
open(p, 'w').write(t)
PY
        echo "patched  $F5"
    else
        echo "ok       $F5 (already patched)"
    fi
done
