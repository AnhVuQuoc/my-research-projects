# Phase 3 regression with the Phase 4 CPU changes

Author: Vu Quoc Anh (SE203519)

This folder is the Phase 3 SoC (CPU plus Timer and SAR ADC) with the three
Phase 4 CPU changes applied, so the full Phase 3 testbench set checks them:

1. `predecode_register.v` and the second `control_unit` (PDEC) in `cpu_top.v`
   (early decode of ra, rb, uses_a, uses_b, is_bz, is_bnz, is_reti, is_wfi, is_hlt).
2. `irq_unit.v`: an interrupt may be taken during a stall or over a taken branch.
3. `halt_unit.v`: `pc_en` also opens on `redirect`.

Testbench changes, both for rule 2 (the new interrupt rule):

* `tb/cpu/tb_irq_unit.v`: reference equations of take, reti_go and wfi.
* `tb/cpu/tb_cpu_irq.v`: the 2 invariants "no interrupt while stalled" and
  "no interrupt over a taken branch" became coverage counters, and the test
  now requires both cases to happen.

Run from this folder:

```bash
bash scripts/run_all.sh        # 9 testbenches
bash scripts/run_cpu_units.sh  # 16 CPU unit testbenches
```

Result: 25 of 25 PASS (`../reports/phase3_regression.log`).
