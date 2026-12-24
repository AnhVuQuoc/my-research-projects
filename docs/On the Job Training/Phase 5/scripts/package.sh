#!/usr/bin/env bash
# =============================================================================
# File    : scripts/package.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Builds the hand-in zip: sources, scripts, docs, reports, the
#           metrics of every layout run and the GDS of the final run. Large
#           run folders, simulation outputs and build folders are left out
#           (they are rebuilt by the scripts).
# Use     : bash scripts/package.sh [main_run]   -> ../p5_risc8_axi_soc_SE203519.zip
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
MAIN=${1:-run_r2_base}                  # Rev 2 signoff layout
NAME=p5_risc8_axi_soc_SE203519
STAGE=$(mktemp -d)/$NAME
mkdir -p "$STAGE"
cp -r Makefile README.md config*.json src tb programs constraints fpga python waves layout "$STAGE"/
mkdir -p "$STAGE/formal" && cp formal/fv_*.v "$STAGE/formal/"            # Rev 2
mkdir -p "$STAGE/scripts" && cp scripts/*.sh scripts/*.py scripts/*.tcl scripts/*.cpp scripts/*.v "$STAGE/scripts/"
mkdir -p "$STAGE/regression" && cp -r regression/asm regression/mem regression/rtl regression/scripts regression/tb "$STAGE/regression/"
mkdir -p "$STAGE/docs" && cp docs/*.md docs/*.py docs/fill.json "$STAGE/docs/" && cp -r docs/fig "$STAGE/docs/"
[ -d docs/out ] && cp docs/out/*.pdf "$STAGE/docs/"
mkdir -p "$STAGE/reports"
for f in reports/*.txt reports/*.rpt reports/gls.log reports/lec_run.log reports/experiments.log \
         reports/formal.log reports/lec_r2_base*.log reports/gls_sdf_*.log reports/tb_*.log; do
    [ -f "$f" ] && cp "$f" "$STAGE/reports/"
done
cp sim/experiments.txt "$STAGE/reports/" 2>/dev/null || true
cp sim/experiments_rev1.txt "$STAGE/reports/" 2>/dev/null || true
cp -r schematics "$STAGE/" 2>/dev/null || true
mkdir -p "$STAGE/waves" && cp waves/*.png waves/*.gtkw waves/*.md waves/views.txt waves/shots.txt "$STAGE/waves/" 2>/dev/null || true
cp -r proof "$STAGE/" 2>/dev/null || true                            # Rev 3.1: signoff proofs
mkdir -p "$STAGE/results" && cp results/risc8_soc_top.synth.v "$STAGE/results/"
mkdir -p "$STAGE/runs_summary"
for r in runs/*/; do
    r=$(basename "$r")
    [ -f "runs/$r/final/metrics.json" ] || continue
    mkdir -p "$STAGE/runs_summary/$r"
    cp "runs/$r/final/metrics.json" "runs/$r/resolved.json" "$STAGE/runs_summary/$r/" 2>/dev/null || true
    python3 scripts/corner_table.py "runs/$r" 10 > "$STAGE/runs_summary/$r/corners.txt"
    ./scripts/signoff_summary "runs/$r" > "$STAGE/runs_summary/$r/signoff_summary.txt" 2>/dev/null || true
done
mkdir -p "$STAGE/runs_summary/$MAIN/gds"
cp "runs/$MAIN/final/gds/risc8_soc_top.gds" "$STAGE/runs_summary/$MAIN/gds/"
if [ -f runs/run_r3/final/gds/risc8_soc_top.gds ]; then           # Rev 3 layout
    mkdir -p "$STAGE/runs_summary/run_r3/gds" && cp runs/run_r3/final/gds/risc8_soc_top.gds "$STAGE/runs_summary/run_r3/gds/"
fi
find "$STAGE" -name "*.vcd" -delete
(cd "$(dirname "$STAGE")" && rm -f "$OLDPWD/../$NAME.zip" && zip -qr "$OLDPWD/../$NAME.zip" "$NAME")
ls -la "../$NAME.zip"
