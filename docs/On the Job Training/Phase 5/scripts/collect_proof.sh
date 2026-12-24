#!/usr/bin/env bash
# =============================================================================
# File    : scripts/collect_proof.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 3.1
# Author  : Vu Quoc Anh (SE203519)
# Job     : gathers every proof of a clean signoff of one LibreLane run into
#           proof/<tag>/ and writes proof/<tag>/INDEX.md: one line of evidence
#           per check (the PASS line, the count, the verdict) and the file it
#           comes from. Fast checks (summary, corners, fanout, pin swaps) are
#           made again here. Slow or tool shell checks (derate, skew, slew
#           margin, GLS with SDF, RTL tests) are copied from reports/ and sim/;
#           a missing one is listed with the command that makes it.
# Use     : bash scripts/collect_proof.sh runs/run_r37      (or make proof RUN=runs/run_r37)
# Output  : proof/<tag>/INDEX.md, proof/<tag>/*.txt, proof/<tag>/librelane/,
#           proof/<tag>/rtl/, proof_<tag>.tar.gz
# Exit    : 0 when every graded proof is present and PASS, 2 otherwise
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
R=${1:-runs/$(ls -t runs 2>/dev/null | head -1)}
R=${R%/}
T=$(basename "$R")
[ -d "$R" ] || { echo "no run directory $R"; exit 2; }
O=proof/$T
rm -rf "$O"
mkdir -p "$O/librelane/sta_checks" "$O/rtl"
IDX=$O/INDEX.md
bad=0
missing=0

# newest step directory of a kind, for example: step openroad-stapostpnr
step() { ls -d "$R"/*-"$1" 2>/dev/null | sort -V | tail -n 1; }
# first line of a file that matches a pattern (grep -m1, empty when none)
first() { grep -m1 -E "$2" "$1" 2>/dev/null || true; }
# copy the first file that exists, else record the command that makes it
take() {   # take <dest name> <command that makes it> <candidate files...>
    local dst=$1 cmd=$2; shift 2
    for f in "$@"; do
        if [ -f "$f" ]; then cp "$f" "$O/$dst"; echo "$O/$dst"; return 0; fi
    done
    echo "MISSING $dst (make it with: $cmd)" >> "$O/MISSING.txt"
    missing=$((missing + 1))
    return 1
}
row() { printf '| %s | %s | `%s` |\n' "$1" "$2" "$3" >> "$IDX"; }

echo "collecting the proofs of $R into $O"
{
    echo "# Signoff proof of $T (Phase 5 RISC8 AXI4-Lite SoC, Rev 3.1)"
    echo
    echo "Author: Vu Quoc Anh (SE203519). Made by scripts/collect_proof.sh on $(date '+%Y-%m-%d %H:%M')."
    echo "Run directory: \`$R\`. Criteria: setup and hold at all 9 corners, the same with a 5 % derate,"
    echo "max slew, max cap and max fanout (SDC 10) at 0, DRC, LVS and antenna at 0 (patch 15 and patch 18)."
    echo
} > "$IDX"

# ---------------------------------------------------------------- 1. fast checks, made again now
[ -x scripts/signoff_summary ] || g++ -O2 -std=c++17 -o scripts/signoff_summary scripts/signoff_summary.cpp
take derate_${T}.txt "librelane --dockerized, then: bash scripts/run_sta_derate.sh $R" \
    reports/derate_${T}.txt reports/derate_${T}_librelane.txt > /dev/null
./scripts/signoff_summary "$R" > "$O/01_signoff_summary.txt" 2>&1
sum_rc=$?
python3 scripts/corner_table.py "$R" 10 > "$O/02_corners.txt" 2>&1
python3 scripts/fanout_check.py "$R" > "$O/04_fanout.txt" 2>&1
N1=$(ls "$R"/*-openroad-cts/risc8_soc_top.nl.v 2>/dev/null | head -n 1)
N2=$R/final/nl/risc8_soc_top.nl.v
if [ -n "$N1" ] && [ -f "$N2" ]; then
    python3 scripts/pin_swap_check.py "$N1" "$N2" > "$O/05_pinswap.txt" 2>&1
fi
[ -f "$O/derate_${T}.txt" ] && mv "$O/derate_${T}.txt" "$O/03_derate.txt"

# ---------------------------------------------------------------- 2. tool shell and slow checks, copied
take 06_slew_margin_ss.txt "tool shell: bash scripts/run_slew_margin.sh $R ss" \
    reports/slew_margin_${T}_ss.txt reports/slew_margin_${T}_ss_librelane.txt > /dev/null
for c in tt ss ff; do
    take 07_skew_$c.txt "tool shell: bash scripts/run_clock_skew.sh $R $c" \
        reports/skew_${T}_$c.txt reports/skew_${T}_${c}_librelane.txt > /dev/null
done
take 08_gls_sdf_tt.log "make gls_sdf RUN=$R CORNER=nom_tt_025C_1v80 PERIOD=10" \
    sim/gls_sdf/${T}_nom_tt_025C_1v80_10.log reports/gls_sdf_${T}_nom_tt_025C_1v80_10_librelane.log > /dev/null
take 08_gls_sdf_ss.log "make gls_sdf RUN=$R CORNER=max_ss_100C_1v60 PERIOD=10" \
    sim/gls_sdf/${T}_max_ss_100C_1v60_10.log reports/gls_sdf_${T}_max_ss_100C_1v60_10_librelane.log > /dev/null

# ---------------------------------------------------------------- 3. LibreLane's own reports
L=$O/librelane
cp "$R/resolved.json" "$L/" 2>/dev/null
cp "$R/final/metrics.json" "$L/" 2>/dev/null
cp "$R/warning.log" "$R/error.log" "$L/" 2>/dev/null
S=$(step openroad-stapostpnr)
if [ -n "$S" ]; then
    cp "$S/summary.rpt" "$L/sta_summary.rpt" 2>/dev/null
    for d in "$S"/*_*C_*; do
        [ -d "$d" ] || continue
        cp "$d/checks.rpt" "$L/sta_checks/$(basename "$d")_checks.rpt" 2>/dev/null
    done
    cp "$S/nom_tt_025C_1v80/skew.max.rpt" "$L/skew.max_nom_tt.rpt" 2>/dev/null
    head -n 400 "$S/max_ss_100C_1v60/max.rpt" > "$L/max_ss_setup_paths_top.rpt" 2>/dev/null
    head -n 400 "$S/min_ff_n40C_1v95/min.rpt" > "$L/min_ff_hold_paths_top.rpt" 2>/dev/null
fi
D=$(step magic-drc);     [ -n "$D" ] && cp "$D"/reports/drc_violations.magic.rpt "$L/" 2>/dev/null
D=$(step klayout-drc);   [ -n "$D" ] && cp "$D"/reports/* "$L/" 2>/dev/null
D=$(step netgen-lvs);    [ -n "$D" ] && cp "$D"/reports/lvs.netgen.rpt "$L/" 2>/dev/null
D=$(ls -d "$R"/*-openroad-checkantennas* 2>/dev/null | sort -V | tail -n 1)
[ -n "$D" ] && cp "$D"/reports/antenna_summary.rpt "$L/" 2>/dev/null
D=$(step misc-reportmanufacturability); [ -n "$D" ] && cp "$D"/manufacturability.rpt "$L/" 2>/dev/null
D=$(step openroad-cts);  [ -n "$D" ] && cp "$D"/openroad-cts.log "$L/" 2>/dev/null
GDS=$R/final/gds/risc8_soc_top.gds
[ -f layout/layout_${T}.png ] && cp layout/layout_${T}.png "$O/" 2>/dev/null

# ---------------------------------------------------------------- 4. RTL to netlist proofs, copied
for f in sim/tb_soc.log sim/tb_systest.log sim/tb_xbar.log sim/tb_arb.log sim/tb_sar_sync.log \
         sim/tb_pynq_core.log reports/test_all.txt reports/formal.log reports/lec_status.txt \
         reports/synth_stat.txt reports/gls.log reports/sta_fmax_tt.rpt reports/sta_fmax_ss.rpt \
         reports/sta_fmax_ff.rpt sim/experiments.txt; do
    [ -f "$f" ] && cp "$f" "$O/rtl/"
done

# ---------------------------------------------------------------- 5. INDEX.md
{
    echo "## Verdict"
    echo
    echo '```'
    first "$O/01_signoff_summary.txt" '^SIGNOFF:'
    echo '```'
    echo
    echo "## Signoff page (01_signoff_summary.txt)"
    echo
    echo '```'
    grep -vE '^\./scripts' "$O/01_signoff_summary.txt"
    echo '```'
    echo
    echo "## Evidence, one line per check"
    echo
    echo "| Check | Evidence | File |"
    echo "|---|---|---|"
} >> "$IDX"
grep -q '^SIGNOFF: ALL TARGETS MET' "$O/01_signoff_summary.txt" || bad=1
row "Timing at 9 corners" "$(first "$O/02_corners.txt" 'max_ss_100C_1v60')" 02_corners.txt
row "Timing with 5 % derate" "$(first "$O/03_derate.txt" '^Worst with derate')" 03_derate.txt
row "Max fanout (SDC 10)" "$(first "$O/04_fanout.txt" 'max fanout violations')" 04_fanout.txt
row "Pin swaps after CTS" "$(first "$O/05_pinswap.txt" 'pin swaps')" 05_pinswap.txt
row "Slew and cap use at ss, 90 %" "$(first "$O/06_slew_margin_ss.txt" '^ +90 %')" 06_slew_margin_ss.txt
for c in tt ss ff; do
    row "Clock skew $c (information)" "$(first "$O/07_skew_$c.txt" '^Worst over')" 07_skew_$c.txt
done
for c in tt ss; do
    g=$(first "$O/08_gls_sdf_$c.log" '^(PASS|FAIL|TEST FAILED)')
    row "GLS with SDF, $c, 10 ns" "$g" 08_gls_sdf_$c.log
    case $g in PASS*) ;; *) bad=1 ;; esac
done
row "LVS (Netgen)" "$(first "$L/lvs.netgen.rpt" 'Final result')" librelane/lvs.netgen.rpt
row "Magic DRC" "$(first "$L/drc_violations.magic.rpt" '[Cc][Oo][Uu][Nn][Tt]')" librelane/drc_violations.magic.rpt
row "Manufacturability" "$(tr '\n' ' ' < "$L/manufacturability.rpt" 2>/dev/null | sed 's/  */ /g' | cut -c1-120)" librelane/manufacturability.rpt
cb=$(grep -oE 'Created [0-9]+ clock buffers' "$L/openroad-cts.log" 2>/dev/null | grep -oE '[0-9]+' | paste -sd, -)
cl=$(grep -oE 'clustering size of [0-9]+ and clustering diameter of [0-9.]+' "$L/openroad-cts.log" 2>/dev/null | head -n 1)
row "CTS (information)" "clock buffers per tree: ${cb:-?}; ${cl:-automatic clustering}" librelane/openroad-cts.log
if [ -f "$GDS" ]; then
    row "GDSII" "$(du -h "$GDS" | cut -f1), md5 $(md5sum "$GDS" | cut -d' ' -f1)" "$GDS"
else
    row "GDSII" "missing" "$GDS"; bad=1
fi
{
    echo
    echo "## RTL to netlist (rtl/)"
    echo
    echo "| Check | Evidence | File |"
    echo "|---|---|---|"
} >> "$IDX"
row "System test, RTL" "$(first "$O/rtl/tb_soc.log" '^(PASS|TEST FAILED)')" rtl/tb_soc.log
row "Firmware test DMA, irq, errors" "$(first "$O/rtl/tb_systest.log" '^(PASS|TEST FAILED)')" rtl/tb_systest.log
row "Interconnect unit test" "$(first "$O/rtl/tb_xbar.log" '^(PASS|TEST FAILED)')" rtl/tb_xbar.log
row "Arbiter unit test" "$(first "$O/rtl/tb_arb.log" '^(PASS|TEST FAILED)')" rtl/tb_arb.log
row "SAR synchronizer test" "$(first "$O/rtl/tb_sar_sync.log" '^(PASS|TEST FAILED)')" rtl/tb_sar_sync.log
row "PYNQ-Z2 block (BFM)" "$(first "$O/rtl/tb_pynq_core.log" '^(PASS|TEST FAILED)')" rtl/tb_pynq_core.log
row "Formal (arbiter, interconnect)" "$(first "$O/rtl/formal.log" '^FORMAL:')" rtl/formal.log
row "LEC RTL vs netlist" "$(first "$O/rtl/lec_status.txt" 'proven|unproven|FAILED')" rtl/lec_status.txt
row "GLS without delays" "$(first "$O/rtl/gls.log" '^(PASS|TEST FAILED)')" rtl/gls.log
row "Synthesis area" "$(first "$O/rtl/synth_stat.txt" 'Chip area')" rtl/synth_stat.txt
if [ -f "$O/MISSING.txt" ]; then
    { echo; echo "## Missing proofs"; echo; echo '```'; cat "$O/MISSING.txt"; echo '```'; } >> "$IDX"
fi

tar czf "proof_${T}.tar.gz" "$O"
echo "wrote $IDX and proof_${T}.tar.gz ($(du -h "proof_${T}.tar.gz" | cut -f1))"
[ -f "$O/MISSING.txt" ] && cat "$O/MISSING.txt"
first "$O/01_signoff_summary.txt" '^SIGNOFF:'
if [ $bad -eq 0 ] && [ $missing -eq 0 ] && [ $sum_rc -eq 0 ]; then
    echo "PROOF: complete, every graded check PASS ($T)"
    exit 0
fi
echo "PROOF: not complete ($missing missing, see $IDX)"
exit 2
