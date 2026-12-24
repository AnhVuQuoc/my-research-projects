# =============================================================================
# find_pdk_lib.sh: sourced by the Rev 3 STA scripts. Sets LIBDIR to the
# sky130_fd_sc_hd liberty folder (Rev 3.1). Author: Vu Quoc Anh (SE203519)
# Order: $LIBDIR if given, $PDK_ROOT/sky130A, a search under $PDK_ROOT and
# ~/.ciel (ciel keeps versions in ~/.ciel/ciel/sky130/versions/<hash>/),
# then the OpenLane 2 path. Needs only bash, find and head.
# =============================================================================
p5_lib=sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
if [ -z "${LIBDIR:-}" ] || [ ! -f "$LIBDIR/sky130_fd_sc_hd__tt_025C_1v80.lib" ]; then
    LIBDIR=""
    for p5_root in "${PDK_ROOT:-}" "$HOME/.ciel" /opt/pdk/share/pdk; do
        [ -n "$p5_root" ] || continue
        if [ -f "$p5_root/$p5_lib" ]; then LIBDIR=$(dirname "$p5_root/$p5_lib"); break; fi
        p5_hit=$(find -L "$p5_root" -maxdepth 10 -path "*$p5_lib" 2>/dev/null | head -n 1)
        if [ -n "$p5_hit" ]; then LIBDIR=$(dirname "$p5_hit"); break; fi
    done
fi
if [ -z "$LIBDIR" ]; then
    echo "ERROR: sky130_fd_sc_hd liberty not found (set LIBDIR=<folder of sky130_fd_sc_hd__tt_025C_1v80.lib>)"
    exit 1
fi
p5_ref=$(dirname "$LIBDIR")
export TLEF=$p5_ref/techlef/sky130_fd_sc_hd__nom.tlef
export CLEF=$p5_ref/lef/sky130_fd_sc_hd.lef
export ELEF=$p5_ref/lef/sky130_ef_sc_hd.lef
