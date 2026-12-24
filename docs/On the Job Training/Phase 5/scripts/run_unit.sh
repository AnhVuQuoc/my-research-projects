#!/usr/bin/env bash
# =============================================================================
# File    : scripts/run_unit.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Unit tests of the P5 parts:
#             tb_bus      bus fabric (RAM, TADC, GPIO, UART, DECERR, SLVERR),
#                         4 times: no wait states, APB_WAIT, AXI_WAIT, both
#             tb_sar_sync SAR controller with the comparator synchronizer
#             tb_xbar     (rev 2) generic AXI4-Lite master on the fabric: W before
#                         AW, back-pressure, parallel read and write, model check,
#                         bus timeout and slave isolation (phase C)
#             tb_arb      (rev 2) 2 random masters through axil_arbiter
#             tb_systest  (rev 2) CPU firmware: DMA, interrupt controller, bus
#                         error capture, clock gate
# Expect  : 8 lines starting with PASS
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p sim
SOC=$(ls src/*.v | grep -v -e prog_rom.v -e risc8_soc_top.v)
fail=0
for d in "" "-DAPB_WAIT" "-DAXI_WAIT" "-DAPB_WAIT -DAXI_WAIT"; do
    iverilog -g2005 -Isrc $d -o sim/bus.out tb/tb_bus.v tb/amba_checker.v $SOC 2>&1 | grep -v timescale
    out=$(cd sim && vvp -n bus.out)
    echo "[${d:-no wait}] $(echo "$out" | grep Latency)"
    echo "$out" | grep -E "^(PASS|TEST FAILED|ERROR)" || fail=1
    echo "$out" | grep -q "^PASS" || fail=1
done
iverilog -g2005 -Wall -Isrc -o sim/sar.out tb/tb_sar_sync.v src/sar_adc_ctrl.v 2>&1 | grep -v timescale
(cd sim && vvp -n sar.out) | tee sim/tb_sar_sync.log | grep -E "^(DIV|PASS|TEST)"
grep -q "^PASS" sim/tb_sar_sync.log || fail=1
FAB=$(ls src/*.v | grep -v -e prog_rom.v -e risc8_soc_top.v -e risc8_soc.v -e cpu_core.v)
iverilog -g2005 -Isrc -o sim/xbar.out tb/tb_xbar.v tb/amba_checker.v $FAB 2>&1 | grep -v timescale
(cd sim && vvp -n xbar.out) | tee sim/tb_xbar.log | grep -E "^(Phase|PASS|TEST)"
grep -q "^PASS" sim/tb_xbar.log || fail=1
# Rev 2: arbiter with 2 random masters
iverilog -g2005 -Isrc -o sim/arb.out tb/tb_arb.v tb/axil_rand_master.v tb/amba_checker.v src/axil_arbiter.v 2>&1 | grep -v timescale
(cd sim && vvp -n arb.out) | tee sim/tb_arb.log | grep -E "^(Grants|PASS|TEST)"
grep -q "^PASS" sim/tb_arb.log || fail=1
# Rev 2: system test run by the CPU (DMA, interrupt controller, error capture, clock gate)
python3 scripts/asm8.py programs/p5_systest.asm sim/systest.mem > /dev/null
iverilog -g2005 -Isrc -o sim/systest.out tb/tb_systest.v tb/amba_checker.v $SOC 2>&1 | grep -v timescale
(cd sim && vvp -n systest.out) | tee sim/tb_systest.log | grep -E "^(Clock|DMA|PASS|TEST|ERROR)"
grep -q "^PASS" sim/tb_systest.log || fail=1
exit $fail
