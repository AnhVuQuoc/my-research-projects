#!/usr/bin/env python3
# =============================================================================
# File    : scripts/make_gtkw.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Writes the GTKWave save files (waves/*.gtkw) for sim/tb_soc.vcd,
#           one per bus story of the study guide. Times are in ps.
#           Rev 2: windows moved to the Rev 2 run (IF2 stage shifts events).
# Use     : python3 scripts/make_gtkw.py
#           gtkwave sim/tb_soc.vcd waves/p5_01_axi_write_read.gtkw &
# =============================================================================
T = 'tb_soc.'
S = T + 'dut.u_soc.'
C = S + 'u_cpu.'
FLAG = {'b': '@28', 'h': '@22', 'd': '@24'}
VIEWS = []


def view(name, title, t0, t1, sig):
    VIEWS.append((name, t0, t1))
    out = ['[*] GTKWave save file, Phase 5 RISC8 AXI4-Lite SoC (Vu Quoc Anh, SE203519)',
           f'[*] {title}',
           f'[*] Use: gtkwave sim/tb_soc.vcd waves/{name}.gtkw &',
           f'[timestart] {t0}', '[size] 1500 1000', '[pos] -1 -1', '[sst_width] 200',
           '[signals_width] 330', '[sst_expanded] 1', '[sst_vpaned_height] 300']
    for s in sig:
        if s.startswith('-'):
            out += ['@200', s]
        else:
            f, path = s.split(' ', 1)
            out += [FLAG[f], path]
    out += ['[pattern_trace] 1', '[pattern_trace] 0']
    open(f'waves/{name}.gtkw', 'w').write('\n'.join(out) + '\n')


cpu = ['-CPU data port (MEM stage)', 'b ' + S + 'clk', 'h ' + C + 'pc_out[7:0]', 'b ' + S + 'dreq', 'b ' + S + 'dwe',
       'h ' + S + 'daddr[7:0]', 'h ' + S + 'dwdata[7:0]', 'b ' + S + 'ddone', 'h ' + S + 'drdata[7:0]', 'b ' + C + 'freeze']
axi_w = ['-AXI4-Lite write (master side)', 'h ' + S + 'awaddr[31:0]', 'b ' + S + 'awvalid', 'b ' + S + 'awready',
         'h ' + S + 'wdata[31:0]', 'h ' + S + 'wstrb[3:0]', 'b ' + S + 'wvalid', 'b ' + S + 'wready',
         'b ' + S + 'bvalid', 'b ' + S + 'bready', 'h ' + S + 'bresp[1:0]']
axi_r = ['-AXI4-Lite read (master side)', 'h ' + S + 'araddr[31:0]', 'b ' + S + 'arvalid', 'b ' + S + 'arready',
         'b ' + S + 'rvalid', 'b ' + S + 'rready', 'h ' + S + 'rdata[31:0]', 'h ' + S + 'rresp[1:0]']
xbar = ['-interconnect: slave select (0 RAM, 1 TADC, 2 APB)', 'h ' + S + 'x_awvalid[2:0]', 'h ' + S + 'x_arvalid[2:0]',
        'h ' + S + 'u_xbar.wr_sel[1:0]', 'h ' + S + 'u_xbar.rd_sel[1:0]']
apb = ['-APB (bridge -> UART / GPIO)', 'h ' + S + 'u_bridge.state[1:0]', 'h ' + S + 'paddr[31:0]', 'b ' + S + 'pwrite',
       'b ' + S + 'psel_uart', 'b ' + S + 'psel_gpio', 'b ' + S + 'penable', 'b ' + S + 'pready_uart',
       'h ' + S + 'pwdata[31:0]', 'h ' + S + 'prdata_uart[31:0]', 'b ' + S + 'pslverr_gpio']

view('p5_01_axi_write_read', 'Boot: ST to RAM (AXI write, 3 clocks), LD of the TADC ID 0x1F = 0xA8 (AXI read)',
     150000, 700000, cpu + axi_w + axi_r + xbar + ['-TADC register port', 'b ' + S + 'u_tadc.reg_rd',
                                                    'h ' + S + 'u_tadc.reg_addr[3:0]', 'h ' + S + 'u_tadc.reg_rdata[7:0]'])

view('p5_02_apb_uart_tx', 'THR empty interrupt: ISR reads UART STATUS and writes TXDATA through the AXI to APB bridge',
     1340000, 2120000, cpu + ['b ' + S + 'irq_out', 'b ' + C + 'irq_take'] + apb + ['-UART pin', 'b ' + S + 'uart_tx'])

view('p5_03_adc_irq_isr', 'Timer overflow -> ADC sample and 8 bit decisions -> FIFO -> irq -> ISR pops ADC_DATA -> RETI',
     41980000, 42930000,
     ['-timer and ADC (Phase 3 block)', 'b ' + S + 'clk', 'h ' + S + 'u_tadc.u_tadc.u_timer.cnt[7:0]',
      'b ' + S + 'u_tadc.u_tadc.tmr_ovf', 'b ' + T + 'adc_sample', 'h ' + T + 'adc_dac[7:0]', 'b ' + T + 'adc_cmp',
      'b ' + S + 'u_tadc.u_tadc.adc_eoc', 'h ' + S + 'u_tadc.u_tadc.adc_result[7:0]', 'd ' + S + 'u_tadc.u_tadc.fifo_level[3:0]',
      'b ' + S + 'irq_tadc', '-CPU', 'b ' + C + 'irq_take', 'h ' + C + 'pc_out[7:0]', 'b ' + C + 'IRQ.ie',
      'b ' + S + 'dreq', 'h ' + S + 'daddr[7:0]', 'b ' + S + 'dwe', 'h ' + S + 'drdata[7:0]', 'b ' + C + 'freeze',
      'b ' + S + 'u_tadc.reg_rd', 'h ' + S + 'u_tadc.reg_addr[3:0]', 'h ' + T + 'gpio_out[7:0]'])

view('p5_04_wfi_sleep', 'Main loop: DI, mailbox test, WFI (sleep, IE = 0), wake on irq, EI, ISR, RETI',
     42900000, 43950000,
     ['-CPU', 'b ' + S + 'clk', 'h ' + C + 'pc_out[7:0]', 'b ' + C + 'IRQ.ie', 'b ' + C + 'IRQ.sleeping',
      'b ' + T + 'dut.d_sleep', 'b ' + S + 'irq_out', 'b ' + C + 'irq_take', 'b ' + T + 'dut.d_retire',
      '-bus', 'b ' + S + 'dreq', 'h ' + S + 'daddr[7:0]', 'b ' + S + 'dwe', 'b ' + C + 'freeze'])

view('p5_05_decerr', 'BTN0: LD from 0x80 (no slave) -> default slave answers DECERR (11) -> bus_err',
     2521400000, 2521800000, cpu + axi_r + xbar + ['-error flag', 'b ' + S + 'bus_err', 'h ' + T + 'gpio_in[7:0]'])

view('p5_06_slverr_apb', 'BTN1: ST to GPIO IN 0xE4 -> PSLVERR on APB -> SLVERR (10) on B -> bus_err',
     2541950000, 2542300000, cpu + axi_w + ['-APB', 'h ' + S + 'paddr[31:0]', 'b ' + S + 'pwrite', 'b ' + S + 'psel_gpio',
                                            'b ' + S + 'penable', 'b ' + S + 'pready_gpio', 'b ' + S + 'pslverr_gpio'])

open('waves/views.txt', 'w').write('\n'.join(f'{n} {a} {b}' for n, a, b in VIEWS) + '\n')
print('wrote', ', '.join(n for n, _, _ in VIEWS))
