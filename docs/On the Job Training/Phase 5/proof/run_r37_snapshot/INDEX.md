# Signoff proof of run_r37 (snapshot), Phase 5 RISC8 AXI4-Lite SoC, Rev 3.1

Author: Vu Quoc Anh (SE203519). These are the reports of the LibreLane 3.0.17 run of 12/12/2026
(rev37_results.tar.gz), kept so the proof can be read without running anything. On the Ubuntu
machine, `make proof RUN=runs/run_r37` makes the full bundle in proof/run_r37/ (adds the LibreLane
DRC, LVS, antenna and STA reports, metrics.json, the GDS checksum and the RTL logs).

## Verdict

```
SIGNOFF: ALL TARGETS MET (all 9 corners, with 5 % derate)
```

## Signoff page (01_signoff_summary.txt)

```

Signoff summary for runs/run_r37  (P5 criteria: all 9 corners, patch 18)
----------------------------------------------------------------------
check                                 value worst corner      target 
----------------------------------------------------------------------
Setup worst slack (ns)                0.842 max_ss_100C_1v60  >= 0   PASS
Setup TNS (ns)                        0.000                   = 0    PASS
Hold worst slack (ns)                 0.121 min_ff_n40C_1v95  >= 0   PASS
Hold TNS (ns)                         0.000                   = 0    PASS
Setup slack, 5 % derate (ns)          0.265 max_ss_100C_1v60  >= 0   PASS
Hold slack, 5 % derate (ns)           0.088 min_ff_n40C_1v95  >= 0   PASS
Max slew violations                   0.000                   = 0    PASS
Max cap violations                    0.000                   = 0    PASS
Max fanout violations (SDC 10)        0.000                   = 0    PASS
Routing DRC errors                    0.000                   = 0    PASS
Magic DRC errors                      0.000                   = 0    PASS
KLayout DRC errors                    0.000                   = 0    PASS
LVS errors                            0.000                   = 0    PASS
Antenna violating nets                0.000                   = 0    PASS
----------------------------------------------------------------------
For information (not graded):
  'tt' corners: setup WNS 4.494 ns, hold WNS 0.208 ns
  'ss' corners: setup WNS 0.842 ns, hold WNS 0.422 ns
  'ff' corners: setup WNS 5.646 ns, hold WNS 0.121 ns
  clock skew 'tt': flip-flop to flip-flop 0.190 ns, local 0.187 ns  (P4 target 0.100 ns at tt, not defined for P5)
  clock skew 'ss': flip-flop to flip-flop 0.334 ns, local 0.331 ns
  clock skew 'ff': flip-flop to flip-flop 0.129 ns, local 0.127 ns
  ICG clock gating check: setup slack 1.233 ns, hold slack 0.872 ns (inside the setup and hold rows)
  skew.max.rpt worst pair of any check, tt: 0.908 ns, _7716_/CLK -> u_soc.u_cg.u_icg/CLK
----------------------------------------------------------------------
Instances                          22129
Core area (um^2)                   119495
Utilization                        0.580688
Die box (um)                       0.0 0.0 357.22 367.94
----------------------------------------------------------------------
SIGNOFF: ALL TARGETS MET (all 9 corners, with 5 % derate)
GDSII: runs/run_r37/final/gds/risc8_soc_top.gds
```

## Evidence, one line per check

| Check | Evidence | File |
|---|---|---|
| Timing at 9 corners | max_ss_100C_1v60          0.842      0.000     0.445   1.889     109.2     0    0 | `02_corners.txt` |
| Timing with 5 % derate | Worst with derate: setup 0.265 ns (max_ss_100C_1v60), hold 0.088 ns (min_ff_n40C_1v95) | `03_derate.txt` |
| Max fanout (SDC 10) | runs/run_r37: 0 max fanout violations (limit 10, SDC set_max_fanout) | `04_fanout.txt` |
| Pin swaps after CTS | 24 pin swaps, 0 change the logic, 0 not checked: logic kept | `05_pinswap.txt` |
| Slew and cap use at ss, 90 % |    90 %                 0                0 | `06_slew_margin_ss.txt` |
| Clock skew tt (information) | Worst over 3 RC corner(s): flip-flop to flip-flop skew 0.190 ns, local skew 0.187 ns | `07_skew_tt.txt` |
| Clock skew ss (information) | Worst over 3 RC corner(s): flip-flop to flip-flop skew 0.334 ns, local skew 0.331 ns | `07_skew_ss.txt` |
| Clock skew ff (information) | Worst over 3 RC corner(s): flip-flop to flip-flop skew 0.129 ns, local skew 0.127 ns | `07_skew_ff.txt` |
| GLS with SDF, tt, 10 ns | PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519) | `08_gls_sdf_tt.log` |
| GLS with SDF, ss, 10 ns | PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519) | `08_gls_sdf_ss.log` |
| CTS (information) | clock buffers per tree: 2,126,47; clustering size of 9 and clustering diameter of 50. | `librelane/openroad-cts.log` |

## RTL to netlist (rtl/, made in the Claude workspace from the same src/ files)

| Check | Evidence | File |
|---|---|---|
| All RTL tests (make test_all) | 22 PASS lines, 0 TEST FAILED (sim 1, unit 8, regress 11, pynq_sim 1, cosim 1) | `rtl/test_all.txt` |
| System test, RTL | PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519) | `rtl/tb_soc.log` |
| Firmware test DMA, irq, errors | PASS: tb_systest, Rev 2 DMA + interrupts + clock gate (Vu Quoc Anh, SE203519) | `rtl/tb_systest.log` |
| Interconnect unit test | PASS: tb_xbar, generic AXI4-Lite master on the fabric (Vu Quoc Anh, SE203519) | `rtl/tb_xbar.log` |
| Arbiter unit test | PASS: tb_arb, 2 random masters through axil_arbiter (Vu Quoc Anh, SE203519) | `rtl/tb_arb.log` |
| SAR synchronizer test | PASS: tb_sar_sync, SAR with comparator synchronizer (Vu Quoc Anh, SE203519) | `rtl/tb_sar_sync.log` |
| PYNQ-Z2 block (BFM) | PASS: tb_pynq_core, PYNQ-Z2 block seen from the ARM (Vu Quoc Anh, SE203519) | `rtl/tb_pynq_core.log` |
| Formal (arbiter, interconnect) | FORMAL: all results as expected | `rtl/formal.log` |
| LEC RTL vs netlist |   Of those cells 1062 are proven and 0 are unproven. | `rtl/lec_status.txt` |
| GLS without delays | PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519) | `rtl/gls.log` |
| Synthesis area |    Chip area for module '\risc8_soc_top': 47336.649600 | `rtl/synth_stat.txt` |
