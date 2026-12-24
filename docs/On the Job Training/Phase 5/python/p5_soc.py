#!/usr/bin/env python3
# =============================================================================
# File    : python/p5_soc.py
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Python driver for the P5 SoC on the PYNQ-Z2 (runs on the board, in
#           Jupyter). The ARM talks to fpga/p5_pynq_core.v through MMIO, the
#           same register map as its header and as tb/tb_pynq_core.v.
#
#   from p5_soc import P5SoC
#   soc = P5SoC('p5_soc.bit')           # loads the overlay, SoC boots
#   print(soc.read_lines(2))            # ['P5 OK!', 'A0=077']
#   soc.set_vin(0, 2.5); soc.read_lines(1)
#   soc.uart_send(b'\x80')              # PWM 50 %
#   soc.perf()                          # cycles, CPI, sleep %, ...
#   soc.load_asm('../programs/led_count.asm')
#
# Without a board (for a quick check on a PC) pass mmio=<object with read/write>.
# =============================================================================
import os
import sys
import time

VREF = 3.3                      # full scale of the emulated analog front end
FULL = 4096                     # 12-bit voltage codes

REG = {                         # byte offsets, see fpga/p5_pynq_core.v
    'ID': 0x000, 'CTRL': 0x004, 'STATUS': 0x008, 'GPIO_HOST': 0x00C,
    'VIN0': 0x010, 'VIN1': 0x014, 'TRI_DIV': 0x018, 'RC_SHIFT': 0x01C, 'VIN2': 0x020,
    'UART_TX': 0x024, 'UART_RX': 0x028, 'UART_STAT': 0x02C, 'PWM_HIGH': 0x030,
    'CYCLES': 0x034, 'RETIRED': 0x038, 'FREEZE': 0x03C, 'STALL': 0x040,
    'FLUSH': 0x044, 'SLEEP': 0x048, 'IRQS': 0x04C, 'BUSERR': 0x050, 'IMEM': 0x400,
}
CTRL_RUN, CTRL_RX_SRC, CTRL_GPIO_OVR, CTRL_PERF_CLR = 1, 2, 4, 8
ID_VALUE = 0x50350001


class P5SoC:
    def __init__(self, bitfile='p5_soc.bit', mmio=None, ip_name='p5_core'):
        if mmio is None:
            from pynq import Overlay, MMIO          # only on the board
            self.overlay = Overlay(bitfile)
            ip = self.overlay.ip_dict[ip_name]
            mmio = MMIO(ip['phys_addr'], ip['addr_range'])
        self.mmio = mmio
        self.ctrl = CTRL_RUN
        self._rx = bytearray()
        ident = self.rd('ID')
        if ident != ID_VALUE:
            raise RuntimeError(f'ID register reads 0x{ident:08X}, expected 0x{ID_VALUE:08X}: wrong bitstream?')

    # ---------------- raw access ----------------
    def rd(self, name, index=0):
        return self.mmio.read(REG[name] + 4 * index)

    def wr(self, name, value, index=0):
        self.mmio.write(REG[name] + 4 * index, int(value) & 0xFFFFFFFF)

    def _ctrl(self, bits):
        self.ctrl = bits & 0x7
        self.wr('CTRL', bits)

    # ---------------- run control ----------------
    def reset(self, run=True):
        """SoC reset (the PS side keeps running). Clears bus_err in the SoC."""
        self._ctrl(self.ctrl & ~CTRL_RUN)
        time.sleep(0.001)
        if run:
            self._ctrl(self.ctrl | CTRL_RUN)

    def status(self):
        s = self.rd('STATUS')
        return {'halted': s & 1, 'bus_err': (s >> 1) & 1, 'irq': (s >> 2) & 1, 'pwm': (s >> 3) & 1,
                'gpio_out': (s >> 8) & 0xFF, 'gpio_in': (s >> 16) & 0xFF, 'pc': (s >> 24) & 0xFF}

    # ---------------- program RAM ----------------
    def load_program(self, words, run=True):
        """Writes 256 words (missing ones = 0000 = NOP) with the SoC in reset, checks them, runs."""
        words = list(words) + [0] * (256 - len(words))
        self._ctrl(self.ctrl & ~CTRL_RUN)
        for i, w in enumerate(words):
            self.wr('IMEM', w & 0xFFFF, i)
        bad = [i for i, w in enumerate(words) if self.rd('IMEM', i) & 0xFFFF != w & 0xFFFF]
        if bad:
            raise RuntimeError(f'program RAM read back differs at {bad[:8]}')
        self._rx.clear()
        while self.rd('UART_STAT') >> 16 & 0x3FF:       # empty the RX FIFO
            self.rd('UART_RX')
        if run:
            self._ctrl(self.ctrl | CTRL_RUN | CTRL_PERF_CLR)

    def load_asm(self, path, run=True):
        """Assembles with scripts/asm8.py (the same assembler as the chip ROM) and loads."""
        here = os.path.dirname(os.path.abspath(__file__))
        for d in (here, os.path.join(here, '..', 'scripts')):
            if os.path.exists(os.path.join(d, 'asm8.py')) and d not in sys.path:
                sys.path.insert(0, d)
        import asm8
        mem, items = asm8.assemble(path)
        self.load_program(mem, run)
        return len(items)

    def read_program(self):
        return [self.rd('IMEM', i) & 0xFFFF for i in range(256)]

    # ---------------- analog front end emulator ----------------
    def set_vin(self, ch, volts):
        """Channel 0 or 1 input voltage (0 .. 3.3 V)."""
        code = max(0, min(FULL - 1, round(volts / VREF * FULL)))
        self.wr('VIN0' if ch == 0 else 'VIN1', code)
        return code

    def vin2(self):
        """(ch2 filtered PWM, ch3 triangle) in volts, as the emulator holds them now."""
        v = self.rd('VIN2')
        return (v & 0xFFF) * VREF / FULL, (v >> 16 & 0xFFF) * VREF / FULL

    def set_rc(self, shift=14, tri_div=4095):
        self.wr('RC_SHIFT', shift)
        self.wr('TRI_DIV', tri_div)

    @staticmethod
    def expected_code(volts):
        return min(255, int(volts / VREF * FULL) >> 4)

    # ---------------- switches and buttons ----------------
    def set_inputs(self, value):
        """Drive gpio_in from the host: [1:0] channel, [4] BTN0 (DECERR), [5] BTN1 (SLVERR)."""
        self.wr('GPIO_HOST', value)
        self._ctrl(self.ctrl | CTRL_GPIO_OVR)

    def board_inputs(self):
        """Give gpio_in back to the real switches and buttons."""
        self._ctrl(self.ctrl & ~CTRL_GPIO_OVR)

    def select_channel(self, ch):
        self.set_inputs(ch & 3)

    # ---------------- virtual UART ----------------
    def uart_send(self, data):
        if isinstance(data, str):
            data = data.encode()
        for b in data:
            while self.rd('UART_STAT') & 1:           # host TX FIFO full
                pass
            self.wr('UART_TX', b)

    def uart_use_pmod(self, on=True):
        """SoC RX from PMOD JA2 (USB-UART adapter) instead of the host FIFO."""
        self._ctrl(self.ctrl | CTRL_RX_SRC if on else self.ctrl & ~CTRL_RX_SRC)

    def _pull(self):
        n = self.rd('UART_STAT') >> 16 & 0x3FF
        for _ in range(n):
            v = self.rd('UART_RX')
            if v & 0x100:
                self._rx.append(v & 0xFF)

    def read_lines(self, n=1, timeout=2.0):
        """Returns up to n lines sent by the SoC (without \\r\\n)."""
        lines, t0 = [], time.time()
        while len(lines) < n and time.time() - t0 < timeout:
            self._pull()
            while b'\n' in self._rx and len(lines) < n:
                i = self._rx.index(b'\n')
                lines.append(self._rx[:i].decode(errors='replace').rstrip('\r'))
                del self._rx[:i + 1]
            if len(lines) < n:
                time.sleep(0.002)
        return lines

    def flush_lines(self, quiet=0.05):
        """Reads and returns every line until the SoC stays quiet for `quiet` seconds."""
        out = []
        while True:
            got = self.read_lines(100, timeout=quiet)
            if not got:
                return out
            out += got

    # ---------------- measurements ----------------
    def pwm_duty(self):
        return self.rd('PWM_HIGH') / 65536.0

    def clear_perf(self):
        self._ctrl(self.ctrl | CTRL_PERF_CLR)

    def perf(self):
        p = {k.lower(): self.rd(k) for k in ('CYCLES', 'RETIRED', 'FREEZE', 'STALL', 'FLUSH', 'SLEEP', 'IRQS', 'BUSERR')}
        active = p['cycles'] - p['sleep']
        p['active_cpi'] = active / p['retired'] if p['retired'] else float('nan')
        p['sleep_pct'] = 100.0 * p['sleep'] / p['cycles'] if p['cycles'] else 0.0
        return p


def check_register_map(verilog='../fpga/p5_pynq_core.v'):
    """Compares REG with the map in the Verilog header (one source of truth)."""
    import re
    found = {}
    for line in open(verilog):
        m = re.match(r'//\s+0x([0-9A-Fa-f]{3})(?:\.\.0x[0-9A-Fa-f]+)?\s+([A-Z0-9_]+)\s', line)
        if m:
            found[m.group(2)] = int(m.group(1), 16)
    bad = {k: (v, found.get(k)) for k, v in REG.items() if found.get(k) != v}
    return bad


if __name__ == '__main__':
    here = os.path.dirname(os.path.abspath(__file__))
    bad = check_register_map(os.path.join(here, '..', 'fpga', 'p5_pynq_core.v'))
    print('register map matches fpga/p5_pynq_core.v' if not bad else f'MISMATCH: {bad}')
