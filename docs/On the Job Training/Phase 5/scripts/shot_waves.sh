#!/usr/bin/env bash
# =============================================================================
# File    : scripts/shot_waves.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 3.1
# Author  : Vu Quoc Anh (SE203519)
# Job     : PNG screenshot of every GTKWave view listed in waves/shots.txt
#           (name, VCD, save file, start and end time in ps, optional
#           window width in px), without a screen
#           (Xvfb), then a cropped copy <name>_crop.png (signals and waves
#           only). One name runs one view: bash scripts/shot_waves.sh p5_05_decerr
# Needs   : gtkwave, xvfb-run, ImageMagick (import), Python with Pillow, and
#           the VCD files: make sim, make axi_waves, make exp_waves
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
ONLY=${1:-}
while read -r name vcd gtkw t0 t1 wid; do
    [ -z "$name" ] && continue
    [ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && continue
    if [ ! -f "$vcd" ]; then echo "SKIP $name: $vcd missing (make sim / axi_waves / exp_waves)"; continue; fi
    printf 'gtkwave::setZoomRangeTimes %s %s\n' "$t0" "$t1" > /tmp/p5_zoom_$name.tcl
    mb=$(( $(stat -c %s "$vcd") / 1000000 ))
    wait_s=$(( 7 + mb / 3 ))
    # window height from the number of rows (22 px each), so views with many
    # signals (p5_07, p5_08: about 170 rows) fit on one picture
    rows=$(grep -cvE '^(\[|\*|@|$)' "$gtkw")
    hgt=$(( 300 + 22 * rows ))
    [ "$hgt" -lt 1000 ] && hgt=1000
    # optional 6th column of shots.txt: window width (wide signal names need more)
    wid=${wid:-1500}
    sed "s/^\[size\] .*/[size] $wid $hgt/" "$gtkw" > /tmp/p5_view_$name.gtkw
    xvfb-run -a -s "-screen 0 ${wid}x${hgt}x24" bash -c "
        gtkwave -S /tmp/p5_zoom_$name.tcl $vcd /tmp/p5_view_$name.gtkw > /tmp/gtkw_$name.log 2>&1 &
        P=\$!; sleep $wait_s; import -window root waves/$name.png; kill \$P 2>/dev/null || true"
    echo "wrote waves/$name.png"
done < waves/shots.txt
PY=python3
[ -x /usr/bin/python3 ] && /usr/bin/python3 -c "import PIL" 2>/dev/null && PY=/usr/bin/python3
$PY scripts/crop_waves.py
