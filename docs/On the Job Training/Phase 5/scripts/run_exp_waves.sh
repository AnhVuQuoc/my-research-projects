#!/usr/bin/env bash
# =============================================================================
# File    : scripts/run_exp_waves.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 2
# Author  : Vu Quoc Anh (SE203519)
# Job     : One VCD per experiment of run_experiments.sh, so each experiment
#           can be seen next to the baseline in GTKWave:
#             sim/exp/e0_base.vcd      baseline (same RTL as make sim)
#             sim/exp/e1_nofwd.vcd     -DNO_FORWARDING
#             sim/exp/e2a_apbwait.vcd  -DAPB_WAIT   (UART 2 clocks slower)
#             sim/exp/e2b_axiwait.vcd  -DAXI_WAIT   (Timer/ADC 2 clocks slower)
#             sim/exp/e3_all.vcd       the three switches together
#             sim/exp/e5_regdone.vcd   -DREG_DONE   (registered bus response)
#             sim/exp/e4_irq.vcd       115200 baud, TX by THR-empty interrupt
#             sim/exp/e4_poll.vcd      115200 baud, TX by polling (p5_polltx)
#           Bus level dump (the AXI_VCD block of tb_soc): every AXI4-Lite and
#           APB wire, CPU port, dbg_* counters, cpu_clk, uart_tx. E0..E5 are
#           recorded over the whole 2.57 ms run (about 20 MB each); E4 runs
#           20 ms so only 2,000..4,000 us is recorded.
#           sim/tb_soc.vcd of make sim is not touched.
# Use     : bash scripts/run_exp_waves.sh [e0 e1 e2a e2b e3 e5 e4]  (default all)
#           then: gtkwave sim/exp/<name>.vcd waves/p5_09_exp.gtkw &
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p sim/exp
python3 scripts/asm8.py programs/p5_main.asm src/prog_rom.v fpga/firmware.mem > /dev/null
python3 scripts/asm8.py programs/p5_polltx.asm sim/prog_rom_polltx.v > /dev/null
SRCS=$(ls src/*.v | grep -v prog_rom.v)
# keep the whole run VCD of make axi_waves: each experiment writes the same
# file name sim/tb_soc_axi.vcd, so park it and put it back at the end
[ -f sim/tb_soc_axi.vcd ] && mv sim/tb_soc_axi.vcd sim/tb_soc_axi.vcd.keep
trap '[ -f sim/tb_soc_axi.vcd.keep ] && mv sim/tb_soc_axi.vcd.keep sim/tb_soc_axi.vcd' EXIT
one() {   # one <file name> <rom> <defines...>
    local name=$1 rom=$2; shift 2
    iverilog -g2005 -Isrc -DNO_VCD -DAXI_VCD "$@" -o sim/exp_wave.out tb/tb_soc.v tb/amba_checker.v $SRCS "$rom" 2>&1 | grep -v timescale
    local log
    log=$(cd sim && vvp -n exp_wave.out)
    mv sim/tb_soc_axi.vcd "sim/exp/$name.vcd"
    local res cpi
    res=$(echo "$log" | grep -q "^PASS" && echo PASS || echo FAIL)
    cpi=$(echo "$log" | sed -n 's/^Active CPI = .* = \([0-9.]*\)$/\1/p')
    printf '%-16s %-4s  active CPI %-5s  -> sim/exp/%s.vcd (%s)\n' "$name" "$res" "$cpi" "$name" "$(du -h "sim/exp/$name.vcd" | cut -f1)"
}
LIST=${*:-e0 e1 e2a e2b e3 e5 e4}
for e in $LIST; do
    case $e in
        e0)  one e0_base     src/prog_rom.v ;;
        e1)  one e1_nofwd    src/prog_rom.v -DNO_FORWARDING ;;
        e2a) one e2a_apbwait src/prog_rom.v -DAPB_WAIT ;;
        e2b) one e2b_axiwait src/prog_rom.v -DAXI_WAIT ;;
        e3)  one e3_all      src/prog_rom.v -DNO_FORWARDING -DAPB_WAIT -DAXI_WAIT ;;
        e5)  one e5_regdone  src/prog_rom.v -DREG_DONE ;;
        e4)  one e4_irq  src/prog_rom.v        -DEXP_LOAD -DCPB_REAL -DAXI_VCD_T0_US=2000 -DAXI_VCD_T1_US=4000
             one e4_poll sim/prog_rom_polltx.v -DEXP_LOAD -DCPB_REAL -DAXI_VCD_T0_US=2000 -DAXI_VCD_T1_US=4000 ;;
        *)   echo "unknown experiment: $e (use e0 e1 e2a e2b e3 e5 e4)" ;;
    esac
done
python3 scripts/make_exp_gtkw.py
