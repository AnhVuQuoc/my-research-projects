#!/usr/bin/env python3
# =============================================================================
# File    : python/test_cosim.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Runs the REAL board driver (p5_soc.P5SoC) against the RTL of the
#           PYNQ-Z2 block (tb/tb_cosim.v under Icarus Verilog) through two
#           named pipes. The driver cannot tell it is not on the board: the
#           same register reads and writes reach the same Verilog. This tests
#           the Python code before the board is available.
# Run     : python3 python/test_cosim.py        (from the project folder)
# Expect  : last line "PASS: test_cosim ..."
# =============================================================================
import os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
SIM = os.path.join(ROOT, 'sim')
sys.path.insert(0, HERE)
from p5_soc import P5SoC, VREF


class FifoMMIO:
    """pynq.MMIO look-alike: each read / write becomes one AXI4-Lite transfer in the simulator."""
    def __init__(self, cmd, rsp):
        self.cmd = open(cmd, 'w', buffering=1)
        self.rsp = open(rsp, 'r')
        self.n = 0

    def _do(self, line):
        self.cmd.write(line + '\n')
        self.n += 1
        return self.rsp.readline().strip()

    def read(self, offset):
        return int(self._do(f'R {offset:x} 0'), 16)

    def write(self, offset, value):
        self._do(f'W {offset:x} {value:x}')

    def advance(self, clocks):              # simulated time only (no real board needs this)
        self._do(f'T {clocks:x} 0')

    def quit(self):
        self._do('Q 0 0')


def main():
    os.makedirs(SIM, exist_ok=True)
    srcs = [os.path.join(ROOT, 'src', f) for f in sorted(os.listdir(os.path.join(ROOT, 'src')))
            if f.endswith('.v') and f not in ('prog_rom.v', 'risc8_soc_top.v')]
    subprocess.run(['iverilog', '-g2005', '-I', os.path.join(ROOT, 'src'), '-o', os.path.join(SIM, 'cosim.out'),
                    os.path.join(ROOT, 'tb', 'tb_cosim.v'), os.path.join(ROOT, 'tb', 'amba_checker.v'),
                    os.path.join(ROOT, 'fpga', 'p5_pynq_core.v')] + srcs, check=True)
    for f in ('cosim_cmd.fifo', 'cosim_rsp.fifo'):
        p = os.path.join(SIM, f)
        if os.path.exists(p):
            os.remove(p)
        os.mkfifo(p)
    vvp = subprocess.Popen(['vvp', '-n', 'cosim.out'], cwd=SIM)
    mm = FifoMMIO(os.path.join(SIM, 'cosim_cmd.fifo'), os.path.join(SIM, 'cosim_rsp.fifo'))
    errors = []
    check = lambda ok, msg: (print(('  ok   ' if ok else '  FAIL ') + msg), None if ok else errors.append(msg))
    t0 = time.time()

    soc = P5SoC(mmio=mm)                                     # reads and checks the ID register
    print('P5SoC driver connected to the RTL (ID ok)')
    lines = soc.read_lines(2, timeout=30)
    check(lines == ['P5 OK!', 'A0=077'], f'boot lines {lines}')

    code = soc.set_vin(0, 2.5)
    lines = soc.read_lines(1, timeout=30)
    exp = soc.expected_code(code * VREF / 4096)
    check(lines == [f'A0={exp:03d}'], f'set_vin(0, 2.5 V) -> {lines}, expected A0={exp:03d}')

    soc.select_channel(1)                                    # GPIO override, like SW0
    soc.set_vin(1, 1.2)
    lines = soc.read_lines(1, timeout=30)
    check(lines == [f'A1={soc.expected_code(1.2):03d}'], f'channel 1 at 1.2 V -> {lines}')

    soc.uart_send(b'\xc0')                                   # PWM 75 %
    mm.advance(140000)
    duty = soc.pwm_duty()
    check(abs(duty - 0.75) < 0.002, f'uart_send(0xC0) -> PWM duty {duty:.4f}')

    soc.set_inputs(0x10)                                     # BTN0: DECERR demo
    mm.advance(4000)
    soc.set_inputs(0x00)
    st = soc.status()
    check(st['bus_err'] == 1, f'BTN0 -> bus_err {st["bus_err"]}')
    p = soc.perf()
    check(p['retired'] > 0 and p['irqs'] > 0, f'perf: {p["cycles"]} cycles, {p["retired"]} instr, '
          f'sleep {p["sleep_pct"]:.0f} %, active CPI {p["active_cpi"]:.2f}, {p["irqs"]} irqs')

    n = soc.load_asm(os.path.join(ROOT, 'programs', 'led_count.asm'))
    mm.advance(20000); g0 = soc.status()['gpio_out']
    mm.advance(20000); g1 = soc.status()['gpio_out']
    check(g1 != g0 and soc.status()['bus_err'] == 0, f'load_asm(led_count, {n} words): gpio_out {g0} -> {g1}, bus_err cleared')

    mm.quit()
    vvp.wait(timeout=30)
    print(f'{mm.n} MMIO transfers in {time.time() - t0:.1f} s')
    if errors:
        print(f'TEST FAILED: {len(errors)} errors')
        sys.exit(1)
    print('PASS: test_cosim, Python driver against the RTL (Vu Quoc Anh, SE203519)')


if __name__ == '__main__':
    main()
