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
