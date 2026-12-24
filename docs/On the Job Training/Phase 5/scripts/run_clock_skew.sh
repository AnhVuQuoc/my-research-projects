#!/usr/bin/env bash
# =============================================================================
# run_clock_skew.sh: flip-flop to flip-flop clock skew of a routed run (Rev 3.1)
# Author : Vu Quoc Anh (SE203519)
# Usage  : bash scripts/run_clock_skew.sh runs/<tag> [tt|ss|ff]
# Output : reports/skew_<tag>_<corner>.txt (table) and sim/skew_<tag>_<corner>.lat
# Why    : the "Clock skew" metric of the flow (skew.max.rpt) is the worst pair
#          of ANY timing check, and since Rev 3 that pair is a flip-flop that
#          drives the enable of an ICG cell -> the CLK pin of that ICG. This
#          script reports the clock arrival per branch (CPU gated, always on,
#          root) and the spread over all flip-flops.
# Rev 3.1: no Python (the LibreLane tool shell may have none), the liberty is
#          searched under ~/.ciel, the old report is deleted first, and a
#          failure prints the STA log instead of leaving an old report.
# Patch 14: runs nom, min and max SPEF (the 3 RC corners of 'tt'), adds the
#          setup and hold slack of the ICG clock gating check, and writes
#          the worst values last.
# Patch 15: adds the local skew (flip-flop pairs joined by a data path). The
#          report is information for signoff_summary, not a graded target.
# env    : LIBDIR, STA (falls back to openroad), RCS (default "nom min max")
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
RUN=${1:?usage: run_clock_skew.sh runs/<tag> [tt|ss|ff]}
C=${2:-tt}
TAG=$(basename "$RUN")
. scripts/find_pdk_lib.sh
case $C in
    tt) L=tt_025C_1v80 ;;
    ss) L=ss_100C_1v60 ;;
    ff) L=ff_n40C_1v95 ;;
    *)  echo "corner must be tt, ss or ff"; exit 1 ;;
esac
mkdir -p sim reports
export REPORT=reports/skew_${TAG}_$C.txt
rm -f "$REPORT"
export LIB=$LIBDIR/sky130_fd_sc_hd__$L.lib
export NETLIST=$RUN/final/nl/risc8_soc_top.nl.v
export SDC=constraints/risc8_soc.sdc
export TAG CORNER=$C
# Rev 3.1 (patch 14): one STA run per RC corner (nom, min, max SPEF), the
# same three corners the flow uses for "tt" (nom_tt, min_tt, max_tt). The
# report keeps every table and ends with the worst value.
STA=${STA:-sta}
command -v "$STA" >/dev/null 2>&1 || STA=openroad
FINAL=$REPORT
: > "$FINAL.tmp"
DONE=0
for RC in ${RCS:-nom min max}; do
    SPEF=""
    for f in "$RUN"/final/spef/$RC/*.spef "$RUN"/final/spef/*${RC}*/*.spef "$RUN"/final/spef/*${RC}*.spef; do
        if [ -f "$f" ]; then SPEF=$f; break; fi
    done
    if [ -z "$SPEF" ]; then echo "note: no $RC SPEF in $RUN/final/spef, skipped"; continue; fi
    export SPEF RC
    export OUT=sim/skew_${TAG}_${C}_$RC.lat
    export REPORT=sim/skew_${TAG}_${C}_$RC.part
    rm -f "$REPORT"
    for f in "$LIB" "$NETLIST"; do
        if [ ! -f "$f" ]; then echo "ERROR: missing input '$f'"; rm -f "$FINAL.tmp"; exit 1; fi
    done
    LOG=sim/skew_${TAG}_${C}_$RC.log
    $STA -no_splash -exit scripts/clock_latency.tcl > "$LOG" 2>&1
    OKLINE=""
    while read -r a b; do if [ "$a" = RESULT ]; then OKLINE=$b; fi; done < "$LOG"
    if [ -z "$OKLINE" ] || [ ! -f "$REPORT" ]; then
        rm -f "$REPORT" "$FINAL.tmp"
        echo "ERROR: $STA did not write $REPORT. Last lines of $LOG:"
        tail -n 15 "$LOG"
        exit 1
    fi
    cat "$REPORT" >> "$FINAL.tmp"
    echo "" >> "$FINAL.tmp"
    DONE=$((DONE + 1))
done
if [ "$DONE" -eq 0 ]; then
    rm -f "$FINAL.tmp"
    echo "ERROR: no SPEF found in $RUN/final/spef"
    exit 1
fi
# worst flip-flop skew and worst gating check slack over the RC corners
# worst values over the RC corners in plain bash (awk is missing in the
# LibreLane 3.0.17 container): values have 3 decimals, compare in thousandths
to_milli() { local v=$1 s=1; [[ $v == -* ]] && { s=-1; v=${v#-}; }; v=${v/./}; echo $(( s * 10#$v )); }
from_milli() { local m=$1 s=""; (( m < 0 )) && { s="-"; m=$(( -m )); }; printf "%s%d.%03d" "$s" $(( m / 1000 )) $(( m % 1000 )); }
WM=""; LM=""
while IFS= read -r line; do
    case $line in
        "Flip-flop to flip-flop skew"*)
            v=${line##*: }; v=${v%% *}; m=$(to_milli "$v")
            if [ -z "$WM" ] || (( m > WM )); then WM=$m; fi ;;
        "Local skew"*)
            v=${line##*|skew| }; v=${v%% *}; m=$(to_milli "$v")
            if [ -z "$LM" ] || (( m > LM )); then LM=$m; fi ;;
    esac
done < "$FINAL.tmp"
W=n/a; LW=n/a
[ -n "$WM" ] && W=$(from_milli "$WM")
[ -n "$LM" ] && LW=$(from_milli "$LM")
echo "Worst over $DONE RC corner(s): flip-flop to flip-flop skew $W ns, local skew $LW ns" >> "$FINAL.tmp"
echo "(information: the P4 target was 0.100 ns at tt, and P5 grades setup and hold slack instead, patch 15)" >> "$FINAL.tmp"
mv "$FINAL.tmp" "$FINAL"
cat "$FINAL"
