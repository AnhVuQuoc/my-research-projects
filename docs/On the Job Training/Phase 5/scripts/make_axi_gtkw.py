#!/usr/bin/env python3
# =============================================================================
# File    : scripts/make_axi_gtkw.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2), Rev 2
# Author  : Vu Quoc Anh (SE203519)
# Job     : Writes two GTKWave save files that show the whole bus at once:
#             waves/p5_07_axi_full.gtkw     sim/tb_soc_axi.vcd (whole tb_soc run)
#             waves/p5_08_axi_dma_err.gtkw  sim/tb_systest.vcd (DMA, arbiter,
#                                           DECERR capture, clock gate)
#           Signals are in collapsible groups, in the order a transfer takes:
#           CPU port, CPU master, DMA master, arbiter, fabric, interconnect,
#           3 slave ports, APB, errors and interrupts.
# Use     : make axi_waves      (runs both simulations, then this script)
#           gtkwave sim/tb_soc_axi.vcd waves/p5_07_axi_full.gtkw &
#           gtkwave sim/tb_systest.vcd waves/p5_08_axi_dma_err.gtkw &
# =============================================================================
FLAG = {'b': '@28', 'h': '@22', 'd': '@24'}


def groups(S, C):
    """Signal groups for a risc8_soc instance S (path ends with '.')."""
    X, A, B, D, Y = S + 'u_xbar.', S + 'u_arb.', S + 'u_bridge.', S + 'u_dma.', S + 'u_sys.'
    return [
        ('1. clock, CPU data port (MEM stage)', True, [
            'b ' + S + 'clk', 'b ' + S + 'rst_n', 'b ' + S + 'cpu_clk', 'b ' + S + 'cg_idle',
            'h ' + C + 'pc_out[7:0]', 'b ' + S + 'dreq', 'b ' + S + 'dwe', 'h ' + S + 'daddr[7:0]',
            'h ' + S + 'dwdata[7:0]', 'b ' + S + 'ddone', 'h ' + S + 'drdata[7:0]', 'b ' + C + 'freeze']),
        ('2. master 0 = CPU (axil_master)', True, [
            'h ' + S + 'awaddr[31:0]', 'b ' + S + 'awvalid', 'b ' + S + 'awready',
            'h ' + S + 'wdata[31:0]', 'h ' + S + 'wstrb[3:0]', 'b ' + S + 'wvalid', 'b ' + S + 'wready',
            'b ' + S + 'bvalid', 'b ' + S + 'bready', 'h ' + S + 'bresp[1:0]',
            'h ' + S + 'araddr[31:0]', 'b ' + S + 'arvalid', 'b ' + S + 'arready',
            'b ' + S + 'rvalid', 'b ' + S + 'rready', 'h ' + S + 'rdata[31:0]', 'h ' + S + 'rresp[1:0]']),
        ('3. master 1 = DMA (dma8)', True, [
            'h ' + D + 'state[1:0]', 'b ' + D + 'busy', 'h ' + D + 'src[7:0]', 'h ' + D + 'dst[7:0]', 'd ' + D + 'len[7:0]',
            'h ' + S + 'dm_awaddr[31:0]', 'b ' + S + 'dm_awvalid', 'b ' + S + 'dm_awready',
            'h ' + S + 'dm_wdata[31:0]', 'b ' + S + 'dm_wvalid', 'b ' + S + 'dm_wready',
            'b ' + S + 'dm_bvalid', 'h ' + S + 'dm_bresp[1:0]',
            'h ' + S + 'dm_araddr[31:0]', 'b ' + S + 'dm_arvalid', 'b ' + S + 'dm_arready',
            'b ' + S + 'dm_rvalid', 'h ' + S + 'dm_rdata[31:0]', 'h ' + S + 'dm_rresp[1:0]']),
        ('4. arbiter (owner 0 = CPU, 1 = DMA)', True, [
            'b ' + A + 'wreq0', 'b ' + A + 'wreq1', 'b ' + S + 'wr_lock', 'b ' + S + 'wr_owner', 'b ' + A + 'wr_prio',
            'b ' + A + 'r0', 'b ' + A + 'r1', 'b ' + S + 'rd_lock', 'b ' + S + 'rd_owner', 'b ' + A + 'rd_prio']),
        ('5. fabric = arbiter -> interconnect', True, [
            'h ' + S + 'f_awaddr[31:0]', 'b ' + S + 'f_awvalid', 'b ' + S + 'f_awready',
            'h ' + S + 'f_wdata[31:0]', 'h ' + S + 'f_wstrb[3:0]', 'b ' + S + 'f_wvalid', 'b ' + S + 'f_wready',
            'b ' + S + 'f_bvalid', 'b ' + S + 'f_bready', 'h ' + S + 'f_bresp[1:0]',
            'h ' + S + 'f_araddr[31:0]', 'b ' + S + 'f_arvalid', 'b ' + S + 'f_arready',
            'b ' + S + 'f_rvalid', 'b ' + S + 'f_rready', 'h ' + S + 'f_rdata[31:0]', 'h ' + S + 'f_rresp[1:0]']),
        ('6. interconnect (sel 0 RAM, 1 TADC, 2 APB, 3 default/error)', True, [
            'h ' + X + 'aw_dec[1:0]', 'h ' + X + 'wr_sel[1:0]', 'b ' + X + 'wr_busy', 'b ' + X + 'w_known', 'b ' + X + 'w_done',
            'h ' + X + 'ar_dec[1:0]', 'h ' + X + 'rd_sel[1:0]', 'b ' + X + 'rd_busy',
            'd ' + X + 'wr_timer[7:0]', 'd ' + X + 'rd_timer[7:0]', 'b ' + X + 'wr_tout', 'b ' + X + 'rd_tout',
            'h ' + X + 'iso[2:0]', 'b ' + X + 's_bto', 'b ' + X + 's_rto']),
        ('7. slave ports (bit 0 RAM, 1 TADC, 2 APB bridge)', False, [
            'h ' + S + 'x_awaddr[31:0]', 'h ' + S + 'x_awvalid[2:0]', 'h ' + S + 'x_awready[2:0]',
            'h ' + S + 'x_wdata[31:0]', 'h ' + S + 'x_wstrb[3:0]', 'h ' + S + 'x_wvalid[2:0]', 'h ' + S + 'x_wready[2:0]',
            'h ' + S + 'x_bvalid[2:0]', 'h ' + S + 'x_bready[2:0]',
            'h ' + S + 'bresp0[1:0]', 'h ' + S + 'bresp1[1:0]', 'h ' + S + 'bresp2[1:0]',
            'h ' + S + 'x_araddr[31:0]', 'h ' + S + 'x_arvalid[2:0]', 'h ' + S + 'x_arready[2:0]',
            'h ' + S + 'x_rvalid[2:0]', 'h ' + S + 'x_rready[2:0]',
            'h ' + S + 'rdata0[31:0]', 'h ' + S + 'rdata1[31:0]', 'h ' + S + 'rdata2[31:0]',
            'h ' + S + 'rresp0[1:0]', 'h ' + S + 'rresp1[1:0]', 'h ' + S + 'rresp2[1:0]']),
        ('8. APB (bridge -> DMA regs, SYSCTL, GPIO, UART)', True, [
            'h ' + B + 'state[1:0]', 'h ' + S + 'paddr[31:0]', 'b ' + S + 'pwrite', 'h ' + S + 'pstrb[3:0]',
            'b ' + S + 'psel_dma', 'b ' + S + 'psel_sys', 'b ' + S + 'psel_gpio', 'b ' + S + 'psel_uart',
            'b ' + S + 'penable', 'h ' + S + 'pwdata[31:0]',
            'b ' + S + 'pready_dma', 'b ' + S + 'pready_sys', 'b ' + S + 'pready_gpio', 'b ' + S + 'pready_uart',
            'h ' + B + 'prdata[31:0]', 'b ' + B + 'pslverr']),
        ('9. errors and interrupts', True, [
            'b ' + S + 'bus_err', 'h ' + S + 'last_resp[1:0]', 'b ' + Y + 'err_evt',
            'b ' + Y + 'e_valid', 'h ' + Y + 'e_addr[7:0]', 'b ' + Y + 'e_wr', 'b ' + Y + 'e_m', 'b ' + Y + 'e_to',
            'h ' + Y + 'e_resp[1:0]', 'b ' + Y + 'e_ovf',
            'b ' + S + 'irq_tadc', 'b ' + S + 'irq_uart', 'b ' + S + 'irq_dma', 'h ' + Y + 'irq_en[3:0]',
            'h ' + Y + 'pend[3:0]', 'b ' + S + 'irq_out', 'b ' + C + 'irq_take']),
    ]


def write(name, vcd, title, t0, zoom, grp, extra=()):
    out = ['[*] GTKWave save file, Phase 5 RISC8 AXI4-Lite SoC Rev 2 (Vu Quoc Anh, SE203519)',
           f'[*] {title}', f'[*] Use: gtkwave sim/{vcd} waves/{name}.gtkw &',
           f'[timestart] {t0}', '[size] 1600 1000', '[pos] -1 -1', f'*{zoom:.6f} {t0} -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1 -1',
           '[sst_width] 220', '[signals_width] 360', '[sst_expanded] 1', '[sst_vpaned_height] 300']
    for title_, opened, sig in list(grp) + list(extra):
        out += ['@800200' if opened else '@c00200', '-' + title_]
        for s in sig:
            f, path = s.split(' ', 1)
            out += [FLAG[f], path]
        out += ['@1000200' if opened else '@1401200', '-' + title_]
    out += ['[pattern_trace] 1', '[pattern_trace] 0']
    open(f'waves/{name}.gtkw', 'w').write('\n'.join(out) + '\n')


S = 'tb_soc.dut.u_soc.'
write('p5_07_axi_full', 'tb_soc_axi.vcd',
      'Whole tb_soc run, every AXI4-Lite / APB wire. Starts at the boot transfers (ST to RAM, LD of the TADC ID)',
      150000, -11.0, groups(S, S + 'u_cpu.'),
      [('10. chip pins', False, ['b tb_soc.uart_tx', 'h tb_soc.gpio_in[7:0]', 'h tb_soc.gpio_out[7:0]'])])

S = 'tb_systest.dut.'
write('p5_08_axi_dma_err', 'tb_systest.vcd',
      'p5_systest.asm: DMA copies RAM 0..3 -> 4..7 while the CPU sleeps, then a DECERR is captured by SYSCTL',
      0, -12.0, groups(S, S + 'u_cpu.'))
print('wrote waves/p5_07_axi_full.gtkw, waves/p5_08_axi_dma_err.gtkw')
