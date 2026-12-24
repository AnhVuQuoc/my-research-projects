#!/usr/bin/env python3
# =============================================================================
# File    : scripts/make_exp_gtkw.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 2
# Author  : Vu Quoc Anh (SE203519)
# Job     : GTKWave views for the experiment VCDs of run_exp_waves.sh:
#             waves/p5_09_exp.gtkw     E0, E1, E2a, E2b, E3, E5 (opens on the
#                                      boot transfers, 150 .. 1,000 ns)
#             waves/p5_10_exp_e4.gtkw  E4 irq / poll (opens on 2,000 .. 4,000 us)
#           One signal list for all experiments, so two GTKWave windows (base
#           and an experiment) can be read line by line.
# Use     : gtkwave sim/exp/e0_base.vcd waves/p5_09_exp.gtkw &
#           gtkwave sim/exp/e1_nofwd.vcd waves/p5_09_exp.gtkw &
# =============================================================================
FLAG = {'b': '@28', 'h': '@22', 'd': '@24'}
S = 'tb_soc.dut.u_soc.'
C = S + 'u_cpu.'
GROUPS = [
    ('A. CPU: progress and lost clocks (E1, E3: stall; E2, E5: freeze; E4: sleep)', [
        'b ' + S + 'clk', 'b ' + S + 'cpu_clk', 'h ' + C + 'pc_out[7:0]',
        'b ' + S + 'dbg_retire', 'b ' + S + 'dbg_stall', 'b ' + S + 'dbg_flush',
        'b ' + S + 'dbg_freeze', 'b ' + S + 'dbg_sleep', 'b ' + C + 'irq_take']),
    ('B. CPU data port (one LD / ST = dreq ... ddone)', [
        'b ' + S + 'dreq', 'b ' + S + 'dwe', 'h ' + S + 'daddr[7:0]', 'h ' + S + 'drdata[7:0]',
        'b ' + S + 'ddone', 'b ' + C + 'freeze']),
    ('C. AXI master (E5: done one clock after RVALID / BVALID)', [
        'b ' + S + 'awvalid', 'b ' + S + 'awready', 'b ' + S + 'wvalid', 'b ' + S + 'bvalid',
        'b ' + S + 'arvalid', 'b ' + S + 'arready', 'b ' + S + 'rvalid', 'h ' + S + 'rdata[31:0]']),
    ('D. slave ports, bit 1 = Timer/ADC (E2b: AWREADY / ARREADY 2 clocks late)', [
        'h ' + S + 'x_awvalid[2:0]', 'h ' + S + 'x_awready[2:0]',
        'h ' + S + 'x_arvalid[2:0]', 'h ' + S + 'x_arready[2:0]', 'h ' + S + 'x_rvalid[2:0]']),
    ('E. APB to the UART (E2a: PREADY 2 clocks late; E4 poll: STATUS read in a loop)', [
        'h ' + S + 'u_bridge.state[1:0]', 'h ' + S + 'paddr[31:0]', 'b ' + S + 'pwrite',
        'b ' + S + 'psel_uart', 'b ' + S + 'penable', 'b ' + S + 'pready_uart',
        'h ' + S + 'pwdata[31:0]', 'b ' + S + 'irq_uart', 'b ' + S + 'irq_out']),
    ('F. pins', ['b tb_soc.uart_tx', 'h tb_soc.gpio_out[7:0]']),
]


def write(name, title, t0, zoom):
    out = ['[*] GTKWave save file, Phase 5 RISC8 AXI4-Lite SoC Rev 2 (Vu Quoc Anh, SE203519)',
           f'[*] {title}', f'[timestart] {t0}', '[size] 1600 1000', '[pos] -1 -1',
           f'*{zoom:.6f} {t0} -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1',
           '[sst_width] 220', '[signals_width] 330', '[sst_expanded] 1', '[sst_vpaned_height] 300']
    for t, sig in GROUPS:
        out += ['@800200', '-' + t]
        for x in sig:
            f, path = x.split(' ', 1)
            out += [FLAG[f], path]
        out += ['@1000200', '-' + t]
    out += ['[pattern_trace] 1', '[pattern_trace] 0']
    open(f'waves/{name}.gtkw', 'w').write('\n'.join(out) + '\n')


write('p5_09_exp', 'Experiments E0..E3, E5 (sim/exp/*.vcd): boot transfers, 150 .. 1,000 ns', 150000, -11.0)
write('p5_10_exp_e4', 'Experiment 4 (sim/exp/e4_irq.vcd, e4_poll.vcd): 115200 baud, recorded 2,000 .. 4,000 us', 2000000000, -21.0)
print('wrote waves/p5_09_exp.gtkw, waves/p5_10_exp_e4.gtkw')
