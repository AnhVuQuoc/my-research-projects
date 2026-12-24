#!/usr/bin/env bash
# =============================================================================
# File    : scripts/make_schematic.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 3.1
# Author  : Vu Quoc Anh (SE203519)
# Job     : RTL schematic of every module of src/, one level of hierarchy per
#           picture (sub-modules stay as boxes), written into schematics/,
#           one folder per group:
#             1_chip_top   risc8_soc_top (pins, reset_sync, prog_rom, SoC)
#             2_soc        risc8_soc (CPU, clock gate, masters, arbiter, DMA,
#                          interconnect, RAM, TADC, bridge, APB slaves)
#             3_cpu        cpu_core and every pipeline block
#             4_axi_dma    AXI4-Lite masters, arbiter, interconnect, slaves,
#                          AXI to APB bridge, DMA
#             5_apb        APB slaves (GPIO, UART, SYSCTL, register file)
#             6_periph     timer, SAR ADC, UART core, FIFO, reset, ROM
#           For each module: <m>.svg and <m>.png (netlistsvg, gate style) and
#           <m>_graph.svg and <m>_graph.png (Yosys "show", Graphviz block graph).
#           schematics/INDEX.md lists every picture.
# Use     : bash scripts/make_schematic.sh              (every module)
#           bash scripts/make_schematic.sh dma8 cpu_core (only these)
# Needs   : yosys, graphviz (dot), netlistsvg (npm install -g netlistsvg),
#           rsvg-convert (librsvg2-bin)
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
YOSYS=${YOSYS:-yosys}
command -v "$YOSYS" >/dev/null 2>&1 || YOSYS=yowasp-yosys

group() {
    case $1 in
        risc8_soc_top) echo 1_chip_top ;;
        risc8_soc) echo 2_soc ;;
        cpu_core|alu|control_unit|fetch_register|forwarding_unit|ex_mem_register|hazard_unit|flag_register|\
        instruction_register|halt_unit|mem_wb_register|id_ex_register|mux2|mux3|irq_unit|register_file|\
        predecode_register|program_counter) echo 3_cpu ;;
        axil_master|axil_arbiter|axil_interconnect|axil_ram|axil_tadc|axil2reg8|axil2apb|dma8|clock_gate) echo 4_axi_dma ;;
        apb_gpio|apb_uart|apb_sysctl|apb_regs8) echo 5_apb ;;
        *) echo 6_periph ;;
    esac
}

ALL=$(grep -h "^module " src/*.v | awk '{print $2}' | tr -d '(#;')
MODS=${*:-$ALL}
SRCS=$(ls src/*.v | tr '\n' ' ')
TMP=sim/schem_tmp
mkdir -p "$TMP"
for m in $MODS; do
    g=$(group "$m")
    d=schematics/$g
    mkdir -p "$d"
    # coarse RTL cells ($add, $mux, $dff ...) are easier to read than gates
    if ! $YOSYS -q -p "read_verilog -Isrc $SRCS; hierarchy -top $m; proc; opt -purge; wreduce; opt_clean -purge; \
        write_json $TMP/$m.json; show -format dot -prefix $TMP/${m}_graph -notitle -stretch -width $m" >/dev/null 2>"$TMP/$m.log"; then
        echo "SKIP $m (yosys failed, see $TMP/$m.log)"
        continue
    fi
    dot -Tsvg "$TMP/${m}_graph.dot" -o "$d/${m}_graph.svg"
    rsvg-convert -w 2400 --keep-aspect-ratio -b white "$d/${m}_graph.svg" -o "$d/${m}_graph.png" 2>/dev/null || true
    # short labels: "$paramod\uart8_cpu_if\CLKS_PER_BIT=..." -> module name
    python3 - "$TMP/$m.json" <<'PY'
import json, sys
f = sys.argv[1]; d = json.load(open(f))
short = lambda t: t.split('\\')[1] if t.startswith('$paramod') and '\\' in t else t
d['modules'] = {short(k): v for k, v in d['modules'].items()}
for mod in d['modules'].values():
    for c in mod.get('cells', {}).values():
        c['type'] = short(c['type'])
json.dump(d, open(f, 'w'))
PY
    if command -v netlistsvg >/dev/null && timeout 180 netlistsvg "$TMP/$m.json" -o "$d/$m.svg" >/dev/null 2>&1; then
        rsvg-convert -w 2400 --keep-aspect-ratio -b white "$d/$m.svg" -o "$d/$m.png" 2>/dev/null || true
        echo "wrote $d/$m.svg/.png and $d/${m}_graph.svg/.png"
    else
        rm -f "$d/$m.svg"
        echo "wrote $d/${m}_graph.svg/.png (netlistsvg missing, too large or timed out)"
    fi
done

# index of every picture
{
    echo "# Schematics, Phase 5 RISC8 AXI4-Lite SoC (Vu Quoc Anh, SE203519)"
    echo
    echo "Made by scripts/make_schematic.sh from src/*.v (Yosys: proc, opt, wreduce)."
    echo "<m>.svg/.png: netlistsvg (gate style). <m>_graph.svg/.png: Yosys show (block graph)."
    echo "Sub-modules stay as boxes, so each picture shows one level of the hierarchy."
    if [ -d schematics/0_block_diagrams ]; then
        echo
        echo "## 0_block_diagrams"
        echo
        echo "Block diagrams of the guides (Graphviz, WaveDrom). <name>.png has Vietnamese labels, <name>_en.png English labels."
        echo
        for f in schematics/0_block_diagrams/*_en.png; do
            [ -f "$f" ] || continue
            b=$(basename "$f" _en.png)
            echo "- \`$b\` | [EN](./0_block_diagrams/${b}_en.png) | [VI](./0_block_diagrams/$b.png)"
        done
    fi
    for g in 1_chip_top 2_soc 3_cpu 4_axi_dma 5_apb 6_periph; do
        [ -d schematics/$g ] || continue
        echo
        echo "## $g"
        echo
        for f in schematics/$g/*_graph.svg; do
            [ -f "$f" ] || continue
            m=$(basename "$f" _graph.svg)
            n=""
            [ -f schematics/$g/$m.png ] && n=" | [netlistsvg](./$g/$m.png)"
            echo "- \`$m\` | [graph](./$g/${m}_graph.png)$n"
        done
    done
} > schematics/INDEX.md
echo "wrote schematics/INDEX.md"
