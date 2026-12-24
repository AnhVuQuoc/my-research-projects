#!/usr/bin/env python3
# =============================================================================
# mutation_uart.py: mutation testing of the UART testbench (Phase 4)
# Author : Vu Quoc Anh (SE203519)
# Job    : Injects one bug at a time into a copy of the UART RTL, runs
#          tb_uart8_cpu_if, and reports whether the testbench caught it
#          (FAILED line, or no PASS line). A testbench that lets a mutant pass
#          has a hole. Usage: python3 scripts/mutation_uart.py [M1 M4 ...]
# =============================================================================
import os, re, shutil, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = ['uart8_cpu_if.v', 'uart_tx.v', 'uart_rx.v']
MUTANTS = [
    ('M1 overrun keeps the new byte', 'uart8_cpu_if.v',
     'wire rx_room = ~rx_valid | rd_rxdata;', 'wire rx_room = 1\'b1;'),
    ('M2 W1C clears the wrong flag', 'uart8_cpu_if.v',
     '(frame_err & ~(wr_status & wdata[4]))', '(frame_err & ~(wr_status & wdata[3]))'),
    ('M3 THR starts while the shifter is busy', 'uart8_cpu_if.v',
     'wire       tx_start = thr_full & ~tx_busy;', 'wire       tx_start = thr_full;'),
    ('M4 write accepted only when THR empty', 'uart8_cpu_if.v',
     'wire       thr_take = wr_txdata & (~thr_full | tx_start);', 'wire       thr_take = wr_txdata & ~thr_full;'),
    ('M5 IRQ_EN mask ignored for RX', 'uart8_cpu_if.v',
     'assign irq = (irq_en[0] & rx_valid)', 'assign irq = (rx_valid)'),
    ('M6 RXDATA read does not clear RX_VALID', 'uart8_cpu_if.v',
     '        else if (rd_rxdata)\n            rx_valid <= 1\'b0;', ''),
    ('M7 no start-bit recheck (glitch accepted)', 'uart_rx.v',
     '                        if (!rx_sync)\n                            state <= S_DATA;', '                        if (1\'b1)\n                            state <= S_DATA;'),
    ('M8 sample at the bit edge, not the middle', 'uart_rx.v',
     'localparam [CW-1:0] HALF = (CLKS_PER_BIT - 1) / 2;', 'localparam [CW-1:0] HALF = 0;'),
    ('M9 no armed flag (break starts frames)', 'uart_rx.v',
     '                    else if (armed) begin', '                    else if (1\'b1) begin'),
    ('M10 framing error not reported', 'uart_rx.v',
     '                            ferr  <= 1\'b1;', '                            ferr  <= 1\'b0;'),
    ('M11 TX sends MSB first', 'uart_tx.v',
     '                    tx <= shreg[0];', '                    tx <= shreg[7];'),
    ('M12 TX stop bit is 0', 'uart_tx.v',
     '                    tx <= 1\'b1;                               // stop bit', '                    tx <= 1\'b0;'),
]

def run(srcdir):
    out = os.path.join(srcdir, 'sim.out')
    cmd = ['iverilog', '-g2005', '-o', out, os.path.join(ROOT, 'tb', 'tb_uart8_cpu_if.v')] + \
          [os.path.join(srcdir, f) for f in FILES]
    if subprocess.run(cmd, capture_output=True).returncode != 0:
        return 'COMPILE ERROR'
    try:
        r = subprocess.run(['vvp', '-n', out], capture_output=True, text=True, timeout=600, cwd=srcdir)
        log = r.stdout
    except subprocess.TimeoutExpired:
        return 'CAUGHT (timeout)'
    if re.search(r'^PASS:', log, re.M):
        return 'SURVIVED'
    m = re.search(r'^FAILED:.*?(\d+) errors', log, re.M)
    return f'CAUGHT ({m.group(1)} errors)' if m else 'CAUGHT (no PASS line)'

def main():
    caught = 0
    pick = sys.argv[1:]
    todo = [m for m in MUTANTS if not pick or m[0].split()[0] in pick]
    for name, f, old, new in todo:
        d = tempfile.mkdtemp()
        for g in FILES:
            shutil.copy(os.path.join(ROOT, 'src', g), d)
        text = open(os.path.join(d, f)).read()
        if text.count(old) != 1:
            print(f'{name:45s} PATTERN NOT FOUND'); sys.exit(1)
        open(os.path.join(d, f), 'w').write(text.replace(old, new))
        res = run(d)
        caught += res.startswith('CAUGHT')
        print(f'{name:45s} {res}')
        shutil.rmtree(d)
    print(f'RESULT: {caught}/{len(todo)} mutants caught')
    sys.exit(0 if caught == len(todo) else 1)

if __name__ == '__main__':
    main()
