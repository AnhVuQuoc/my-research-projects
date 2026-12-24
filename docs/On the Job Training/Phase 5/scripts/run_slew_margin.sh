#!/usr/bin/env bash
# =============================================================================
# run_slew_margin.sh: distance to the slew and capacitance limits (Rev 3.1)
# Author : Vu Quoc Anh (SE203519)
# Usage  : bash scripts/run_slew_margin.sh prep                  (needs python3)
#          bash scripts/run_slew_margin.sh runs/<tag> [ss|tt|ff]  (needs sta or openroad)
# Output : sim/slew/*.lib (prep), reports/slew_margin_<tag>_<corner>.txt
# Why    : OpenLane 2 reports 0 slew and 0 cap violations at ss for this chip,
#          LibreLane 3.0.17 reported 14 and 2 for the same RTL and config. The
#          count of pins above 90, 80 and 70 % of the limits can be compared
#          between runs of one tool.
# Rev 3.1: the scaled liberty copies are made by "prep" (Python, run it in
#          Ubuntu), the count runs without Python (LibreLane tool shell), the
#          old report is deleted first and a failure prints the STA log.
# env    : LIBDIR, STA (falls back to openroad)
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/find_pdk_lib.sh
FACT="1.0 0.9 0.8 0.7"
PCT=(100 90 80 70)
mkdir -p sim/slew reports
if [ "${1:-}" = prep ]; then
    command -v python3 >/dev/null 2>&1 || { echo "ERROR: prep needs python3 (run it in Ubuntu)"; exit 1; }
    for L in ss_100C_1v60 tt_025C_1v80 ff_n40C_1v95; do
        for F in $FACT; do
            python3 - "$LIBDIR/sky130_fd_sc_hd__$L.lib" "sim/slew/${L}_$F.lib" "$F" <<'PY'
import re, sys
src, dst, f = sys.argv[1], sys.argv[2], float(sys.argv[3])
t = open(src).read()
t = re.sub(r'(max_transition\s*:\s*)([0-9.eE+-]+)', lambda m: f"{m.group(1)}{float(m.group(2)) * f:.6g}", t)
t = re.sub(r'(max_capacitance\s*:\s*)([0-9.eE+-]+)', lambda m: f"{m.group(1)}{float(m.group(2)) * f:.6g}", t)
open(dst, 'w').write(t)
PY
        done
    done
    echo "prep done: $(ls sim/slew/*.lib | wc -l) liberty copies in sim/slew (from $LIBDIR)"
    exit 0
fi
RUN=${1:?usage: run_slew_margin.sh prep | runs/<tag> [ss|tt|ff]}
C=${2:-ss}
TAG=$(basename "$RUN")
case $C in
    ss) L=ss_100C_1v60; S=max ;;
    tt) L=tt_025C_1v80; S=nom ;;
    ff) L=ff_n40C_1v95; S=min ;;
    *)  echo "corner must be ss, tt or ff"; exit 1 ;;
esac
OUT=reports/slew_margin_${TAG}_$C.txt
rm -f "$OUT"
export NETLIST=$RUN/final/nl/risc8_soc_top.nl.v
export SDC=constraints/risc8_soc.sdc
SPEF=""
for f in "$RUN"/final/spef/$S/*.spef "$RUN"/final/spef/*$S*/*.spef "$RUN"/final/spef/*$S*.spef; do
    if [ -f "$f" ]; then SPEF=$f; break; fi
done
export SPEF
for f in "$NETLIST" "$SPEF"; do
    if [ ! -f "$f" ]; then echo "ERROR: missing input '$f'"; exit 1; fi
done
if [ ! -f "sim/slew/${L}_1.0.lib" ]; then
    if command -v python3 >/dev/null 2>&1; then bash "$0" prep || exit 1
    else echo "ERROR: run 'bash scripts/run_slew_margin.sh prep' in Ubuntu first (needs python3)"; exit 1; fi
fi
STA=${STA:-sta}
command -v "$STA" >/dev/null 2>&1 || STA=openroad
LOG=sim/slew/margin_${TAG}_$C.log
ROWS=""
i=0
for F in $FACT; do
    export LIB=sim/slew/${L}_$F.lib
    R=""
    while read -r a b c; do
        if [ "$a" = RESULT ]; then R="$b $c"; fi
    done < <($STA -no_splash -exit scripts/slew_margin.tcl 2>&1 | tee "$LOG")
    if [ -z "$R" ]; then
        echo "ERROR: $STA gave no RESULT line. Last lines of $LOG:"
        tail -n 15 "$LOG"
        exit 1
    fi
    set -- $R
    ROWS+=$(printf "%5s %%            %6s           %6s" "${PCT[$i]}" "$1" "$2")$'\n'
    i=$((i + 1))
done
{
    echo "Slew / capacitance limit use, $TAG, $C corner ($L, SPEF $S, $STA)"
    echo "limit scaled to   slew pins over   cap pins over"
    printf "%s" "$ROWS"
} > "$OUT"
cat "$OUT"
