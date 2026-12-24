#!/usr/bin/env bash
# =============================================================================
# File    : scripts/run_regression.sh
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Phase 3 / Phase 4 regression on the P5 versions of the CPU and the
#           Timer/ADC files. The shared files are copied from src/ first, so
#           the old testbenches always check exactly the P5 RTL:
#             9 system/unit testbenches (run_all.sh), 16 CPU unit tests
#             (run_cpu_units.sh), and tb_cpu_irq again with random bus waits
#             (-DRAND_WAIT: ddone comes 0 to 3 clocks late, like AXI).
# Expect  : every line PASS
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/.."
for f in regression/rtl/cpu/*.v regression/rtl/cpu/*.vh regression/rtl/periph/*.v; do
    b=$(basename "$f"); [ -f "src/$b" ] && cp "src/$b" "$f"
done
cd regression
sh scripts/run_all.sh
echo "CPU unit tests: $(sh scripts/run_cpu_units.sh | grep -c "^PASS") PASS"
iverilog -g2005 -Irtl/cpu -DRAND_WAIT -s tb_cpu_irq -o build/tb_cpu_irq_rw.vvp -c scripts/files_cpu.f tb/cpu/tb_cpu_irq.v
(cd build && vvp -n tb_cpu_irq_rw.vvp > tb_cpu_irq_rw.log 2>&1)
echo "RAND_WAIT: $(grep -E '^(PASS|FAILED)' build/tb_cpu_irq_rw.log | tail -1)"
