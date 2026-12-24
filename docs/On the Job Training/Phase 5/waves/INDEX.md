# Phase 5 waveform pictures (waves/)

Author: Vu Quoc Anh (SE203519). Rev 3.1.

Every picture was made by `bash scripts/shot_waves.sh` from the views listed in
`waves/shots.txt` (GTKWave under Xvfb, zoomed to the time window of that view).
`<name>.png` is the full GTKWave window, `<name>_crop.png` keeps only the signal
names and the waves. Open the live view with the `gtkwave` command in the last
column, or make one picture again with `bash scripts/shot_waves.sh <name>`.

## RTL simulation of the full SoC (make sim, sim/tb_soc.vcd, 2.57 ms)

| Picture | What it proves | Window | Live view |
|---|---|---|---|
| p5_01_axi_write_read | Boot code: ST to RAM is one AXI4-Lite write (AW and W together, B one clock later, 3 clocks in all). LD of the TADC ID 0x1F returns 0xA8 (AR, then R) | 150 to 700 ns | `gtkwave sim/tb_soc.vcd waves/p5_01_axi_write_read.gtkw &` |
| p5_02_apb_uart_tx | THR empty interrupt: the ISR reads UART STATUS and writes TXDATA through the AXI to APB bridge (SETUP then ACCESS, PREADY) | 1.34 to 2.12 us | `gtkwave sim/tb_soc.vcd waves/p5_02_apb_uart_tx.gtkw &` |
| p5_03_adc_irq_isr | Timer overflow starts an ADC sample, 8 SAR decisions, result into the FIFO, irq_tadc, ISR pops ADC_DATA, RETI | 41.98 to 42.93 us | `gtkwave sim/tb_soc.vcd waves/p5_03_adc_irq_isr.gtkw &` |
| p5_04_wfi_sleep | Main loop: DI, mailbox test, WFI (cg_idle = 1, cpu_clk stops through the ICG), wake on irq, EI, ISR, RETI | 42.90 to 43.95 us | `gtkwave sim/tb_soc.vcd waves/p5_04_wfi_sleep.gtkw &` |
| p5_05_decerr | BTN0: LD from 0x80 (no slave) goes to the default slave, R answers DECERR (11), bus_err rises | 2521.4 to 2521.8 us | `gtkwave sim/tb_soc.vcd waves/p5_05_decerr.gtkw &` |
| p5_06_slverr_apb | BTN1: ST to the read only GPIO IN register 0xE4 gives PSLVERR on APB, SLVERR (10) on B, bus_err rises | 2541.95 to 2542.30 us | `gtkwave sim/tb_soc.vcd waves/p5_06_slverr_apb.gtkw &` |

## Every AXI4-Lite and APB wire (make axi_waves)

| Picture | What it proves | Window | Live view |
|---|---|---|---|
| p5_07_axi_full_boot | Same boot transfers as p5_01, now with all 5 channels of both masters, the arbiter (owner, lock, priority), the interconnect decode and timers, the APB bridge and the error and interrupt wires (about 170 rows) | 150 to 700 ns | `gtkwave sim/tb_soc_axi.vcd waves/p5_07_axi_full.gtkw &` |
| p5_07_axi_full_decerr | The DECERR of p5_05 seen on every wire: ar_dec = 3, default slave, e_resp, SYSCTL error capture | 2521.4 to 2521.8 us | same as above |
| p5_08_axi_dma_err | p5_systest.asm: the DMA (master 1) copies RAM 0..3 to 4..7 while the CPU sleeps (cpu_clk gated), the arbiter hands the bus to the DMA, then a DECERR is captured by SYSCTL | 0 to 5 us | `gtkwave sim/tb_systest.vcd waves/p5_08_axi_dma_err.gtkw &` |

## Experiments (make exp_waves, sim/exp/*.vcd)

CPI is cycles per retired instruction over the whole run, printed by
`make exp_waves` (the same numbers are in the study guide, chapter 9).

| Picture | Build switch | CPI | What to look at | Window |
|---|---|---|---|---|
| p5_09_exp_e0_base | none (same RTL as make sim) | 1.98 | baseline: dbg_freeze only while a bus access is open | 150 to 1,200 ns |
| p5_09_exp_e1_nofwd | -DNO_FORWARDING | 2.53 | dbg_stall pulses on every back to back dependency | 150 to 1,200 ns |
| p5_09_exp_e2a_apbwait | -DAPB_WAIT | 2.02 | PREADY of the UART 2 clocks late, longer freeze on UART access | 1.3 to 2.3 us |
| p5_09_exp_e2b_axiwait | -DAXI_WAIT | 2.02 | AWREADY / ARREADY of the Timer/ADC 2 clocks late | 150 to 1,200 ns |
| p5_09_exp_e3_all | the three switches together | 2.60 | stall and freeze add up | 150 to 1,200 ns |
| p5_09_exp_e5_regdone | -DREG_DONE | 2.10 | ddone one clock after RVALID / BVALID (registered response) | 150 to 1,200 ns |
| p5_10_exp_e4_irq | 115200 baud, TX by interrupt | 1.99 | dbg_sleep high between bytes, the CPU sleeps | 2 to 4 ms |
| p5_10_exp_e4_poll | 115200 baud, TX by polling | 2.93 | APB reads of STATUS in a loop, no sleep | 2 to 4 ms |

Live views: `gtkwave sim/exp/<run>.vcd waves/p5_09_exp.gtkw &` (E0 to E3, E5)
and `gtkwave sim/exp/e4_irq.vcd waves/p5_10_exp_e4.gtkw &` (E4).

## Make every picture again

```
make waves
```

runs `make sim`, `make axi_waves` and `make exp_waves` (about 5 minutes), then
shoots all 17 views (about 4 minutes). One picture: `make shot VIEW=p5_05_decerr`.
`make exp_waves` parks `sim/tb_soc_axi.vcd` of `make axi_waves` while it runs and
puts it back at the end, so the order of the two does not matter (Rev 3.1).
