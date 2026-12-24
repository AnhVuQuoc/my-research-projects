#!/usr/bin/env bash
# =============================================================================
# File    : scripts/run_experiments.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : The experiments of Part K on our chip, plus Experiment 4 (NEW).
#   E0 baseline   E1 NO_FORWARDING   E2a APB_WAIT   E2b AXI_WAIT   E3 all three
#   Each run is the full tb_soc (all checks must still pass). Reported:
#   active CPI = (cycles - asleep) / instructions, % of time asleep in WFI,
#   lost cycles (bus freeze, flush, hazard stall).
#   E4 (NEW): real 115200 baud, 2,000,000 clocks, input changing: the line
#   sent by "THR empty" interrupts (p5_main) or by polling TX_FULL
#   (p5_polltx, the course way). How long does the CPU sleep?
#   E5 (NEW): `define REG_DONE, the registered bus response of axil_master
#   (timing option for the slow corner): what does the extra clock cost?
# Output  : sim/experiments.txt
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p sim
python3 scripts/asm8.py programs/p5_main.asm src/prog_rom.v fpga/firmware.mem > /dev/null
python3 scripts/asm8.py programs/p5_polltx.asm sim/prog_rom_polltx.v > /dev/null
OUT=sim/experiments.txt
row() {   # name, rom file, defines...
    name=$1; rom=$2; shift 2
    srcs=$(ls src/*.v | grep -v prog_rom.v)
    iverilog -g2005 -Isrc -DNO_VCD "$@" -o sim/exp.out tb/tb_soc.v tb/amba_checker.v $srcs "$rom" 2>&1 | grep -v timescale
    log=$(cd sim && vvp -n exp.out)
    res=$(echo "$log" | grep -q "^PASS" && echo PASS || echo FAIL)
    cpi=$(echo "$log" | sed -n 's/^Active CPI = .* = \([0-9.]*\)$/\1/p')
    slp=$(echo "$log" | sed -n 's/.* asleep (WFI) = \([0-9]*\) %$/\1/p')
    lost=$(echo "$log" | sed -n 's/^Lost cycles: \([0-9]*\) bus wait (freeze), \([0-9]*\) branch.*flush, \([0-9]*\) hazard stall$/\1 \2 \3/p')
    apb=$(echo "$log" | sed -n 's/^APB .* transfers, .* PSLVERR, \([0-9]*\) wait clocks.*/\1/p')
    nb=$(echo "$log" | sed -n 's/^Interrupts taken: \([0-9]*\), bus transfers: \([0-9]*\)$/\1 \2/p')
    printf "%-28s %-5s %6s %6s%% %8s %8s %8s %8s %6s %7s\n" "$name" "$res" "$cpi" "$slp" $lost "$apb" $nb | tee -a $OUT
}
: > $OUT
printf "%-28s %-5s %6s %7s %8s %8s %8s %8s %6s %7s\n" "experiment" "test" "aCPI" "asleep" "freeze" "flush" "stall" "APBwait" "irqs" "xfers" | tee -a $OUT
row "E0 baseline"            src/prog_rom.v
row "E1 NO_FORWARDING"       src/prog_rom.v -DNO_FORWARDING
row "E2a APB_WAIT (UART)"    src/prog_rom.v -DAPB_WAIT
row "E2b AXI_WAIT (TADC)"    src/prog_rom.v -DAXI_WAIT
row "E3 all three"           src/prog_rom.v -DNO_FORWARDING -DAPB_WAIT -DAXI_WAIT
row "E5 REG_DONE (timing)"   src/prog_rom.v -DREG_DONE
row "E4 115200: TX by IRQ"   src/prog_rom.v -DEXP_LOAD -DCPB_REAL
row "E4 115200: TX by poll"  sim/prog_rom_polltx.v -DEXP_LOAD -DCPB_REAL
