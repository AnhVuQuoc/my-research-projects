#!/usr/bin/env bash
# =============================================================================
# run_sta_derate.sh: setup and hold slack at the 9 corners, without and with a
# flat timing derate (on chip variation margin), Rev 3.1 patch 15
# Author : Vu Quoc Anh (SE203519)
# Usage  : bash scripts/run_sta_derate.sh runs/<tag> [percent]   (default 5)
# Output : reports/derate_<tag>.txt, graded by scripts/signoff_summary
# Why    : the signoff SDC of this project has no set_timing_derate, so the
#          flow's STA has no margin for on chip variation. LibreLane declares
#          TIME_DERATING_CONSTRAINT = 5 (%) for its default SDC. This script
#          adds that margin on top of our SDC: -early 0.95 -late 1.05 on cell
#          and net delays of clock and data paths, SDC uncertainty kept.
#          The columns without derate must equal metrics.json (signoff_summary
#          checks that), which proves that this STA reads the design the same
#          way as the flow.
# Run it in the LibreLane tool shell (no Python needed). env: LIBDIR, STA
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
RUN=${1:?usage: run_sta_derate.sh runs/<tag> [percent]}
export DERATE_PCT=${2:-5}
TAG=$(basename "$RUN")
. scripts/find_pdk_lib.sh
mkdir -p sim reports
REPORT=reports/derate_${TAG}.txt
rm -f "$REPORT"
export NETLIST=$RUN/final/nl/risc8_soc_top.nl.v
export SDC=constraints/risc8_soc.sdc
if [ ! -f "$NETLIST" ]; then echo "ERROR: missing $NETLIST"; exit 1; fi
STA=${STA:-sta}
command -v "$STA" >/dev/null 2>&1 || STA=openroad
TMP=sim/derate_${TAG}.tmp
: > "$TMP"
N=0
for L in tt_025C_1v80 ss_100C_1v60 ff_n40C_1v95; do
    export LIB=$LIBDIR/sky130_fd_sc_hd__$L.lib
    if [ ! -f "$LIB" ]; then echo "ERROR: missing $LIB"; rm -f "$TMP"; exit 1; fi
    for RC in nom min max; do
        SPEF=""
        for f in "$RUN"/final/spef/$RC/*.spef "$RUN"/final/spef/*${RC}*/*.spef "$RUN"/final/spef/*${RC}*.spef; do
            if [ -f "$f" ]; then SPEF=$f; break; fi
        done
        if [ -z "$SPEF" ]; then echo "ERROR: no $RC SPEF in $RUN/final/spef"; rm -f "$TMP"; exit 1; fi
        export SPEF CORNER=${RC}_$L PART=sim/derate_${TAG}_${RC}_$L.part
        LOG=sim/derate_${TAG}_${RC}_$L.log
        rm -f "$PART"
        $STA -no_splash -exit scripts/sta_derate.tcl > "$LOG" 2>&1
        OK=""
        while read -r a b; do if [ "$a" = RESULT ]; then OK=$b; fi; done < "$LOG"
        if [ -z "$OK" ] || [ ! -f "$PART" ]; then
            rm -f "$TMP"
            echo "ERROR: $STA failed at corner $CORNER. Last lines of $LOG:"
            tail -n 15 "$LOG"
            exit 1
        fi
        cat "$PART" >> "$TMP"
        N=$((N + 1))
        echo "corner $CORNER done ($N of 9)"
    done
done
{
    echo "Setup and hold slack with a $DERATE_PCT % timing derate, $TAG (ns)"
    echo "derate: early 1 minus $DERATE_PCT %, late 1 plus $DERATE_PCT %, cell and net delays, clock and data, SDC uncertainty kept"
    echo "corner               setup  setup_d   setup_d_tns    hold   hold_d  hold_d_tns"
    cat "$TMP"
    # worst rows in plain bash (awk is missing in the LibreLane 3.0.17 container),
    # values have 3 decimals, so compare them in thousandths
    to_milli() { local v=$1 s=1; [[ $v == -* ]] && { s=-1; v=${v#-}; }; v=${v/./}; echo $(( s * 10#$v )); }
    SM=""; HM=""; SV=""; HV=""; SC=""; HC=""
    while read -r c s0 s1 st1 h0 h1 ht1; do
        ms=$(to_milli "$s1"); mh=$(to_milli "$h1")
        if [ -z "$SM" ] || (( ms < SM )); then SM=$ms; SV=$s1; SC=$c; fi
        if [ -z "$HM" ] || (( mh < HM )); then HM=$mh; HV=$h1; HC=$c; fi
    done < "$TMP"
    echo "Worst with derate: setup $SV ns ($SC), hold $HV ns ($HC)"
} > "$REPORT"
rm -f "$TMP"
cat "$REPORT"
