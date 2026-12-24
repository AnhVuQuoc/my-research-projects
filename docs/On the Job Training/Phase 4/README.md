# Phase 4: Pipelined RISC8 CPU with UART, from RTL to a Signed Off Sky130 Layout

![RTL](https://img.shields.io/badge/RTL-Verilog%202001-blue)
![PDK](https://img.shields.io/badge/PDK-SkyWater%20sky130A-blue)
![Flow](https://img.shields.io/badge/flow-LibreLane%203.0.17-blue)
![Clock](https://img.shields.io/badge/clock-200%20MHz-blue)
![Simulation](https://img.shields.io/badge/simulation%20sets-10%2F10%20PASS-brightgreen)
![LEC](https://img.shields.io/badge/LEC-436%2F436%20proven-brightgreen)
![Mutation](https://img.shields.io/badge/mutants-12%2F12%20caught-brightgreen)
![Signoff](https://img.shields.io/badge/DRC%20%7C%20LVS%20%7C%20antenna-0%20%7C%200%20%7C%200-brightgreen)

**Author:** Vu Quoc Anh (SE203519)<br>
**Program:** GUVI × HCLTech VLSI Design Program, Capstone 4

This project builds a small chip that joins my own 8 bit, 5 stage pipelined RISC CPU (from Phase 3) with a new UART, and takes the whole design from Verilog to a GDSII layout in the SkyWater 130 nm process. After reset, the chip prints `OK!\r\n` on its serial pin and then echoes every byte it receives. The CPU receives each byte through an interrupt and sleeps with `WFI` between bytes, so it is awake for only about 16 clocks per byte.

The chip keeps the pins, the memory map, the acceptance testbench and the SDC of the course reference design, so the course test runs on it unchanged. Inside, the 3 clock reference CPU is replaced by the pipeline, the UART gains a transmit buffer, error flags and an interrupt, and a reset synchronizer protects every flip-flop. The design was verified at 5 levels in Vivado XSim and Icarus Verilog, proven equivalent after synthesis, and signed off with LibreLane at 200 MHz.

<p align="center">
  <img src="docs/images/layout.jpg" width="520" alt="Final GDSII layout of risc8_uart_top">
  <br>
  <em>The final GDSII of <code>risc8_uart_top</code>, rendered with KLayout: 207.88 × 218.60 µm.</em>
</p>

---

## Table of contents

1. [Highlights](#1-highlights)
2. [Where this phase fits](#2-where-this-phase-fits)
3. [System architecture](#3-system-architecture)
4. [The CPU](#4-the-cpu)
5. [The UART](#5-the-uart)
6. [The reset synchronizer](#6-the-reset-synchronizer)
7. [Firmware and the interrupt flow](#7-firmware-and-the-interrupt-flow)
8. [Verification](#8-verification)
9. [Physical design and signoff](#9-physical-design-and-signoff)
10. [Design decisions](#10-design-decisions)
11. [Lessons learned](#11-lessons-learned)
12. [Repository structure](#12-repository-structure)
13. [How to run](#13-how-to-run)
14. [Documentation](#14-documentation)

---

## 1. Highlights

| Area | Result |
|---|---|
| Performance | CPI 1.607 against 3 for the reference CPU. 129.1 MIPS against 77.8 MIPS, **1.66 times** the throughput |
| Power behavior | the CPU sleeps in `WFI` between bytes and wakes for about 16 clocks per received byte |
| Functional verification | 10 of 10 Vivado simulation sets PASS, 6 of 6 Phase 4 testbenches and 25 of 25 Phase 3 testbenches PASS in Icarus Verilog |
| Test quality | 12 of 12 inserted UART bugs caught by mutation testing |
| Equivalence | 436 of 436 points proven between the RTL and the synthesized netlist |
| Gate level simulation | course test PASS, byte times identical to the picosecond in XSim and Icarus |
| Timing at tt, 5 ns clock | setup +0.180 ns, hold +0.325 ns, TNS 0, clock skew 0.022 ns (target 0.100 ns) |
| Physical checks | DRC (router, Magic, KLayout) 0, LVS 0, antenna 0 |
| Size | die 207.88 × 218.60 µm, 5,383 instances, 452 flip-flops |

<p align="center">
  <img src="docs/images/p4_throughput.png" width="900" alt="CPI, Fmax and throughput against the reference design">
</p>

The pipeline runs at a slightly lower clock than the simple reference CPU, but it finishes almost twice as many instructions per clock. The net effect is 1.66 times more work per second, and about 24 % more work per unit of area.

---

## 2. Where this phase fits

Each phase of the program reuses the verified work of the one before it. Phase 4 is the first phase that ends in silicon layout.

```mermaid
flowchart LR
    P1["Phase 1<br/>4 bit, 5 stage pipeline<br/>forwarding, stalls,<br/>ISA model"] --> P2["Phase 2<br/>8 bit RISC core<br/>16 instructions, 8 registers,<br/>Python assembler"]
    P2 --> P3["Phase 3<br/>SoC with interrupts,<br/>Timer and SAR ADC,<br/>UVM and SVA"]
    P3 --> P4["<b>Phase 4</b><br/>pipelined CPU + UART<br/>RTL to GDSII<br/>Sky130, 200 MHz"]
    P4 --> P5["Phase 5<br/>AXI4-Lite SoC<br/>with DMA"]
    style P4 fill:#dbe8fb,stroke:#2f6fdb,stroke-width:2px
```

From Phase 3 this chip takes the CPU, the interrupt unit with `WFI`, and the full Phase 3 regression, which is rerun on every change made to the CPU here.

---

## 3. System architecture

<p align="center">
  <img src="docs/images/chip_block.png" width="820" alt="Chip block diagram">
</p>

The chip has 3 blocks: `reset_sync`, the CPU `cpu_top`, and the UART `uart8_cpu_if`, which contains `uart_tx` and `uart_rx`. The program ROM and a 16 byte data RAM live inside the CPU. The CPU sees the UART as 4 bytes of memory at `0xF0` to `0xF3`. A store (`ST`) writes a UART register and a load (`LD`) reads one, so no special I/O instruction is needed.

### 3.1 Pins of `risc8_uart_top`

| Pin | Direction | Meaning |
|---|---|---|
| `clk` | in | 200 MHz clock (5 ns) |
| `rst_n` | in | asynchronous reset, active low, synchronized inside the chip |
| `uart_rx` | in | serial input, idle high, asynchronous to `clk` |
| `uart_tx` | out | serial output, idle high, 115,200 baud, 8N1 |
| `halted` | out | 1 after the `HLT` instruction |

### 3.2 Internal bus between the CPU and the UART

| Wire | Driven by | Meaning |
|---|---|---|
| `io_cs` | CPU, MEM stage | this clock is a real `LD` or `ST` to `0xF0` to `0xFF`, high for exactly 1 clock |
| `io_we` | CPU | 1 for `ST`, 0 for `LD` |
| `io_addr[3:0]` | CPU | register number |
| `io_wdata[7:0]` | CPU | byte to write |
| `io_rdata[7:0]` | UART | byte read, valid in the same clock |
| `irq` | UART | level interrupt, 1 while any enabled source is active |

<p align="center">
  <img src="docs/images/sch_top.png" width="900" alt="RTL schematic of the chip top">
  <br>
  <em>The top level drawn by Yosys and netlistsvg (<code>make schem</code>): <code>reset_sync</code> feeds the UART directly and the CPU through an inverter, and the I/O bus joins the CPU and the UART.</em>
</p>

---

## 4. The CPU

### 4.1 Why the Phase 3 CPU

| Criterion | Reference CPU (3 clocks) | Phase 2 CPU | Phase 3 CPU (chosen) |
|---|---|---|---|
| CPI | 3, fixed | 1.607 | 1.607 |
| Fmax after routing, tt | 233.3 MHz | about 211.7 MHz | 207.5 MHz |
| Throughput = Fmax / CPI | 77.8 MIPS | about 131 MIPS | 129.1 MIPS |
| Die area | 33,827 µm² | not built | 45,443 µm² |
| MIPS per mm² | 2,300 | not built | 2,841 |
| Memory mapped I/O | yes | would have to be added | yes, verified |
| Interrupts and `WFI` | no | no | yes, verified |
| CPU while waiting for a byte | polls all the time | polls all the time | sleeps, awake about 16 clocks per byte |

The Phase 2 and Phase 3 cores have the same CPI, but only the Phase 3 core already has interrupts, `WFI`, memory mapped I/O and a lockstep regression against an ISA model. That regression is what made every later timing fix safe to try. At the real baud rate the CPU sleeps about 99.9 % of the time (16 of 17,360 clocks per byte).

### 4.2 Pipeline and hazards

The 5 stages are IF, ID, EX, MEM and WB. Branches are decided in ID, and results are forwarded from EX/MEM and MEM/WB back to EX.

| Hazard | Example | Solution | Cost |
|---|---|---|---|
| ALU result needed by the next instruction | `ADD R1, ...` then `SUB ..., R1` | forwarding from EX/MEM and MEM/WB | 0 |
| load use | `LD R1` then `AND ..., R1` | 1 clock stall, then forwarding | 1 clock |
| flag | `AND` then `BNZ` | 1 clock stall | 1 clock |
| taken branch | `JMP`, `BZ`, `BNZ` | decided in ID, the word fetched behind it is flushed | 1 clock |

A benchmark of 1,150 instructions (`bench/bench.asm`) shows where the clocks go:

<p align="center">
  <img src="docs/images/p4_cpi_breakdown.png" width="900" alt="Cycle breakdown of the CPI benchmark">
</p>

```text
CPI         = 1,848 cycles / 1,150 instructions = 1.607
lost cycles = 372 flag stalls + 307 taken branches + 16 load use = 695
1,150 + 695 + 3 (pipeline fill) = 1,848
```

The same 1,150 instructions take 3,450 clocks on the reference CPU, 1.87 times more.

<p align="center">
  <img src="docs/images/w_hazards.png" width="900" alt="Polling loop hazards in GTKWave">
  <br>
  <em>The <code>LD STATUS</code>, <code>AND</code>, <code>BNZ</code> polling loop in GTKWave: 6 clocks per loop (LD, bubble, AND, flag stall, BNZ, flushed slot), so <code>io_cs</code> repeats every 30 ns while the CPU polls.</em>
</p>

### 4.3 What changed for Phase 4

The pipeline itself (forwarding, hazard unit, ALU, register file, pipeline registers) is unchanged. Only these parts differ:

| Change | Description |
|---|---|
| Program ROM | `prog_rom.v` is a `case` table generated from `programs/boot_echo_irq.asm` by `scripts/asm8.py`, so synthesis and LEC need no `.mem` file |
| Data memory | `data_ram.v`, 16 bytes of flip-flops at `0x00` to `0x0F`, as in the course memory map |
| I/O port | with `IO_ENABLE = 1`, accesses to `0xF0` to `0xFF` become the `io_*` bus: `io_cs = io_hit & (LD or ST) & ~rst` |
| Interrupt acceptance | an interrupt may now be taken during a stall or over a taken branch, which removes the interrupt logic from the critical stall loop |
| Early decode | a second `control_unit` (`PDEC`) decodes the register fields and the system instructions in IF, and `predecode_register` (`PDR`) stores them next to the instruction register |

<p align="center">
  <img src="docs/images/predecode.png" width="860" alt="Early decode">
</p>

In Phase 3 the ID stage had to decode the instruction, compare its source registers with the destination in EX, decide the stall and drive the enables of PC and IR, all in one 5 ns cycle. The IF stage only reads the ROM and has time to spare. Decoding one stage earlier into 13 flip-flops takes the decoder out of the critical loop without changing the behavior of any cycle, so the CPI stays 1.607. A simulation check compares the early decode with the normal ID decode in every clock and has never reported a mismatch.

---

## 5. The UART

### 5.1 Frame and timing

<p align="center">
  <img src="docs/images/uart_frame.png" width="820" alt="UART frame">
</p>

```text
CLKS_PER_BIT = 200,000,000 / 115,200 = 1,736 (rounded)
one frame    = 10 bits × 1,736 clocks × 5 ns = 86.8 µs
```

The receiver synchronizes `uart_rx` with 2 flip-flops (`rx_meta`, `rx_sync`), detects the falling edge of the start bit, waits half a bit (867 clocks), checks that the line is still low to reject glitches, then samples every following bit in its middle. Sampling in the middle gives the largest margin against a clock mismatch between sender and receiver: about ±5 % in theory, and −5.0 % to +5.5 % measured.

### 5.2 Register map

| Address | Name | Access | Content |
|---|---|---|---|
| `0x00` to `0x0F` | RAM | RW | 16 bytes of data |
| `0xF0` | `TXDATA` | W | byte to send, goes into the transmit holding register (THR) |
| `0xF1` | `STATUS` | R, W1C | flags below. Writing 1 to bit 3, 4 or 5 clears that flag |
| `0xF2` | `RXDATA` | R | received byte, the read clears `RX_VALID` |
| `0xF3` | `IRQ_EN` | RW | bit 0 receive, bit 1 THR empty, bit 2 any error |
| `0xF4` to `0xFF` | | R | 0 |

| `STATUS` bit | Name | Meaning |
|---|---|---|
| 0 | `TX_FULL` | THR holds a byte, do not write `TXDATA` (the "busy" bit of the course map) |
| 1 | `RX_VALID` | `RXDATA` holds an unread byte |
| 2 | `TX_ACTIVE` | THR full or a frame on the line |
| 3 | `RX_OVR` | sticky: a byte arrived while `RX_VALID` was 1 |
| 4 | `FRAME_ERR` | sticky: a stop bit was 0 |
| 5 | `TX_OVR` | sticky: `TXDATA` was written while `TX_FULL` was 1 |

```text
irq = (IRQ_EN[0] & RX_VALID) | (IRQ_EN[1] & ~TX_FULL) | (IRQ_EN[2] & (RX_OVR | FRAME_ERR | TX_OVR))
```

Bits 0 and 1 of `STATUS` and the addresses `0xF0` to `0xF2` keep their course meaning, so the course firmware and testbench still run.

### 5.3 Changes against the course UART

| Change | Course UART | This UART | Reason |
|---|---|---|---|
| Transmit holding register | the CPU writes the shifter and must wait a whole frame | 1 byte buffer in front of the shifter | the CPU writes the next byte while the current one is on the line, so frames leave back to back |
| Receive overrun | a new byte silently overwrites the unread one | `RX_OVR` is set and the first byte is kept | software sees data loss |
| Framing error and break | a bad frame vanishes, a long low line can create garbage bytes | `FRAME_ERR`, and an `armed` flag waits for the line to go high before a new start bit | robust against noise and a broken line |
| Interrupt | none | level `irq` from 3 maskable sources | interrupt driven firmware |
| Counter width | 16 bits, fixed | `$clog2(CLKS_PER_BIT)` bits | 11 bits are enough for 1,736 |
| Write 1 to clear | none | `STATUS` bits 3 to 5 | clearing one error never touches the others |

<p align="center">
  <img src="docs/images/w_thr.png" width="900" alt="THR in action">
  <br>
  <em>The THR at work during the boot message: as soon as 'O' moves to the shifter (<code>tx_start</code>), the CPU writes 'K' (<code>thr</code> = 0x4B, <code>thr_full</code> = 1), which waits and leaves right behind 'O'. At 16 clocks per bit the frames are 805 ns apart, exactly 1 frame plus 1 clock.</em>
</p>

---

## 6. The reset synchronizer

```verilog
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin     // assertion: immediate, no clock needed
        ff1 <= 1'b0;
        ff2 <= 1'b0;
    end
    else begin            // release: a 1 walks through two flip-flops
        ff1 <= 1'b1;
        ff2 <= ff1;
    end
end
assign rst_n_sync = ff2;
```

Asserting a reset asynchronously is safe and necessary, because the chip must reset even without a clock. Releasing it asynchronously is dangerous. If `rst_n` rises close to a clock edge, some of the 452 flip-flops leave reset in this cycle and others in the next, and the state machines start in an inconsistent state. `reset_sync` asserts at once and releases on the second clock edge. Only `ff1` can go metastable, and it has a full 5 ns to settle before `ff2` samples it.

---

## 7. Firmware and the interrupt flow

<p align="center">
  <img src="docs/images/firmware.png" width="820" alt="Firmware flowchart">
</p>

After reset the main program prints `OK!\r\n`. Each character is built with a different ALU operation (ADD, SUB, SHR, OR, XOR), so the boot message also tests the ALU, and every write to `TXDATA` follows a `TX_FULL` polling loop. The program then writes 1 to `IRQ_EN`, enables interrupts with `EI` and executes `WFI` at `0x4E`. The ISR at `0x10` reads `RXDATA` (which clears the interrupt), stores the byte in RAM and reads it back, waits for a free THR, writes the byte to `TXDATA` and returns with `RETI` to `0x4F`, where `JMP sleep` goes back to `WFI`.

The sequence below follows one received byte through the chip, with the times measured in RTL simulation:

```mermaid
sequenceDiagram
    participant L as uart_rx line
    participant U as UART (uart8_cpu_if)
    participant C as CPU (cpu_top)
    participant T as uart_tx line
    Note over C: asleep in WFI at 0x4E
    L->>U: frame 0x41 ('A'), stop bit sampled
    U->>U: done at 5,622.5 ns, RX_VALID = 1
    U->>C: irq = 1 at 5,627.5 ns
    C->>C: interrupt taken, EPC = 0x4F, jump to 0x10
    C->>U: LD RXDATA at 5,647.5 ns (reads 0x41, irq drops)
    C->>U: LD STATUS until TX_FULL = 0
    C->>U: ST TXDATA at 5,692.5 ns
    U->>T: start bit of the echo at 5,707.5 ns
    C->>C: RETI to 0x4F, JMP back to WFI
    Note over C: asleep again, about 16 clocks after it woke
```

<p align="center">
  <img src="docs/images/w_byte_in_irq.png" width="900" alt="A byte in, interrupt and echo">
  <br>
  <em>The whole run in GTKWave. The CPU finishes the boot message and sleeps at about 2.65 µs while the line stays busy until 4.15 µs. Every received byte then gives the same chain of events as in the diagram above.</em>
</p>

| Measurement | Reference design | This design |
|---|---|---|
| Last boot byte decoded | 4,458 ns | 4,148 ns |
| Gap between boot bytes | 855 to 870 ns | 805 ns, constant |
| Echo of 'A' decoded | 6,588 ns | 6,468 ns |
| End of received byte to start bit of the echo | about 206 ns (41 clocks) | 85 ns (17 clocks) |
| CPU while waiting | polls forever | asleep |

---

## 8. Verification

### 8.1 Principles

Every testbench is **self checking**. It computes the expected values itself, counts checks and errors, and ends with one `PASS` or `FAILED` line, so the result never depends on someone reading a waveform. Waveforms are used to understand and to debug, not to decide.

```mermaid
flowchart LR
    A["<b>Block</b><br/>reset_sync, UART,<br/>CPU alone"] --> B["<b>Chip</b><br/>course test,<br/>interrupt test"]
    B --> C["<b>Board and netlist</b><br/>Basys 3 wrapper,<br/>gate level sim"]
    C --> D["<b>Regression</b><br/>25 Phase 3<br/>testbenches"]
    D --> E["<b>Formal and mutation</b><br/>LEC 436/436,<br/>12 of 12 mutants"]
```

| Level | Question it answers | Simulation sets |
|---|---|---|
| Block | is each new block right on its own, including corner cases the firmware never creates? | `sim_rst`, `sim_uart`, `sim_cpu` |
| Chip | do the blocks work together at the pins? | `sim_1` (course), `sim_irq` |
| Board and netlist | does the FPGA wrapper work, and does the synthesized netlist behave like the RTL? | `sim_basys3`, `sim_gls` |
| Regression | did the Phase 4 CPU changes break anything that worked in Phase 3? | `sim_p3_irq`, `sim_p3_cpu`, `sim_p3_cirq`, `sim_p3_soc` |
| Formal | is the netlist equal to the RTL for every input, not only the tested ones? | Yosys LEC |
| Mutation | would the tests notice a real bug? | `scripts/mutation_uart.py` |

<p align="center">
  <img src="docs/images/vivado_all_sims.png" width="820" alt="All Vivado simulation sets pass">
</p>

### 8.2 Testbenches

| Testbench | Method | Result |
|---|---|---|
| `tb_reset_sync` | 28 directed checks (power up, assertion and release in the middle of a cycle, glitch), then 300 random assert and release times at 10 ps resolution against an independent model. Checks that `rst_n_sync` only rises on a clock edge and falls within 1 ns of `rst_n` | 1,559 checks, 0 errors |
| `tb_uart8_cpu_if` | Part 1: 54 directed checks (reset values, back to back frames, `TX_OVR`, a write in the exact THR hand over clock, overrun, framing error, a 30 bit break, a 0.3 bit glitch, W1C, all interrupt masks). Part 2: 400 random RX frames with ±2 % baud error and random gaps, 300 TX bytes as fast as `STATUS` allows. Part 3: a baud error sweep from −6 % to +6 % | 1,069 checks, 0 errors |
| `tb_cpu_top` | the CPU with the real firmware and a bus level UART model that holds `TX_FULL` for 20 to 60 random clocks. Checks that `io_cs` lasts exactly 1 clock, that `TXDATA` is never written while full, that `RXDATA` is read once per byte and that the CPU really sleeps | 5,579 checks, 0 errors |
| `tb_risc8_uart` (course, unchanged) | boot message and echo at the pins, at RTL, with a jittery clock and at gate level | `TEST PASSED` in every mode |
| `tb_risc8_uart_irq` | interrupt firmware, 64 random bytes back to back with ±1 % baud error | PASS, CPU asleep 90.2 % of the time at 16 clocks per bit |
| `tb_basys3` | Basys 3 wrapper: 100 MHz, 868 clocks per bit, active high button, LEDs | PASS |
| Phase 3 regression | the 25 Phase 3 testbenches rerun on the modified CPU, including 400 random programs with random interrupts in lockstep with the ISA model | 25 of 25 PASS |

### 8.3 The thinking behind the tests

**Test the blocks where the chip cannot reach.** The firmware never writes `TXDATA` in the exact clock the THR hands its byte to the shifter, and never sends a 30 bit break. Only a block level testbench, which drives the bus like the MEM stage and the line like an external device, can create these cases on purpose.

**Use real numbers for time.** The UART testbench keeps the bit time of the sender as a real number, so it can make the sender faster or slower than the receiver and measure the real tolerance instead of assuming it.

**Prove that the tests can fail.** The first mutation run caught only 10 of 12 mutants. The 2 survivors showed real holes: no test wrote `TXDATA` in the THR hand over clock, and no test checked that a masked `RX_VALID` keeps `irq` low. Both tests were added, and all 12 mutants are now caught. The CPU testbench was checked the same way: ignoring the `IE` bit in the interrupt unit, or letting `io_cs` ignore the `LD` and `ST` condition, is caught at once.

**Two simulators must agree.** Every testbench runs in XSim and in Icarus Verilog. The check counts can differ by a few (1,559 and 1,558 for `tb_reset_sync`), because some checks are counted per event and the 2 simulators order events of the same time step differently. The error count is 0 in both, and the gate level byte times are identical to the picosecond.

**Simulation checks function, STA checks timing.** The course jitter test passes even though the shortest simulated period (4.424 ns) is 0.576 ns below 5 ns, while the routed design has only about 0.43 ns of margin at tt. RTL simulation has no cell delays, so timing is judged by STA alone.

### 8.4 Waveforms

`waves/` holds ready made GTKWave save files, each opened on its own VCD:

| Save file | VCD | What it shows |
|---|---|---|
| `01_reset_boot.gtkw` | `sim/tb_risc8_uart.vcd` | reset release through `reset_sync`, boot, then sleep |
| `02_byte_out.gtkw` | `sim/tb_risc8_uart.vcd` | THR and shifter during the boot message |
| `03_byte_in_irq.gtkw` | `sim/tb_risc8_uart.vcd` | received byte, interrupt, ISR and echo |
| `04_pipeline_hazards.gtkw` | `sim/tb_risc8_uart.vcd` | load use stall, flag stall and flush in the polling loop |
| `uart_01_tx_thr.gtkw` | `sim/tb_uart8_cpu_if.vcd` | TX, back to back frames, `TX_OVR`, write at the THR hand over |
| `uart_02_rx_irq.gtkw` | `sim/tb_uart8_cpu_if.vcd` | synchronizer, mid bit sampling, `RX_VALID`, `irq` |
| `uart_03_rx_errors.gtkw` | `sim/tb_uart8_cpu_if.vcd` | overrun, framing error, break, glitch, W1C |
| `uart_04_overview.gtkw` | `sim/tb_uart8_cpu_if.vcd` | the whole UART testbench, counters and baud sweep |

<p align="center">
  <img src="docs/images/w_uart_rx.png" width="860" alt="UART receive in GTKWave">
  <br>
  <em><code>uart_02_rx_irq.gtkw</code>: the frame 0x3C goes through <code>rx_meta</code> and <code>rx_sync</code> 1 and 2 clocks late, <code>shreg</code> fills LSB first (80, C0, E0, F0, 78, 3C), <code>done</code> sets <code>rx_valid</code> and <code>irq</code>, and the read of <code>RXDATA</code> clears both.</em>
</p>

### 8.5 Equivalence and gate level simulation

Yosys reads the RTL as the gold design and the netlist, with the logic function of every cell, as the gate design. `equiv_make` pairs the signals of the same name, then `equiv_simple -seq 5` and `equiv_induct -seq 5` prove every pair equal for all inputs. All 436 of 436 `$equiv` cells are proven, which shows that synthesis did not change the function. The course testbench then runs on the flattened netlist at the real 1,736 clocks per bit and prints the same 7 bytes at the same times as the RTL, 86.805 µs apart (10 bits × 1,736 clocks × 5 ns, plus 1 clock).

---

## 9. Physical design and signoff

### 9.1 Flow

<p align="center">
  <img src="docs/images/flow.png" width="820" alt="RTL to GDSII flow">
</p>

`config.json` sets the top module, the clock `clk` at 5 ns, the course SDC for both optimization and signoff, a core utilization of 60 % and power straps every 30 µm. The SDC is the course SDC (5 ns clock, 0.25 ns uncertainty, 1 ns input and output delays, maximum fanout 10) plus one line, `set_false_path -from {rst_n uart_rx}`, because both pins enter a 2 flip-flop synchronizer. LibreLane 3.0.17 then runs 76 steps: lint, synthesis, floorplan, power grid, placement with buffering, clock tree synthesis, routing, parasitic extraction, STA at 9 corners, GDSII with Magic and KLayout, DRC and LVS.

### 9.2 Pre layout STA is a diagnosis, not a verdict

STA on the synthesized netlist reports a setup WNS of −3.259 ns at tt. The worst path starts at the reset synchronizer: `rst_n_sync` is driven by a minimum size `dfrtp_1` flip-flop with a fanout of 186, which gives a slew of 4.16 ns and costs 3.23 ns before any logic starts. Synthesis maps logic to cells but builds no buffer trees, and 61 nets exceed the SDC fanout limit of 10. `scripts/run_sta_repair.sh` confirms it:

| Case | Setup WNS (tt) |
|---|---|
| A. Netlist after synthesis, as is | −3.259 ns |
| B. Reset synchronizer flip-flops left out of timing | −0.489 ns |
| C. After `repair_design` (buffers and sizing, no wires yet) | +0.782 ns |

The negative slack comes from missing buffers, not from logic depth. After placement with buffering, CTS and routing, the slack is +0.180 ns.

### 9.3 Signoff

<p align="center">
  <img src="docs/images/signoff_summary.png" width="600" alt="Signoff summary">
</p>

| Check | Result | Target | Verdict |
|---|---|---|---|
| Setup worst slack (tt) | +0.180 ns | ≥ 0 | PASS |
| Hold worst slack (tt) | +0.325 ns | ≥ 0 | PASS |
| Setup and hold TNS (tt) | 0 | 0 | PASS |
| Clock skew | 0.022 ns | ≤ 0.100 ns | PASS |
| DRC of router, Magic and KLayout | 0 | 0 | PASS |
| LVS errors | 0 | 0 | PASS |
| Antenna violating nets | 0 | 0 | PASS |

The course signs this chip off at the typical corner. The other corners are shown for information:

<p align="center">
  <img src="docs/images/p4_fmax_corners.png" width="720" alt="Fmax by process corner">
</p>

| Process corner | Setup WNS (worst RC) | Hold WNS (worst) | Fmax |
|---|---|---|---|
| tt, 25 °C, 1.80 V | +0.180 ns | +0.325 ns | 207.5 to 213.9 MHz |
| ff, −40 °C, 1.95 V | +1.926 ns | +0.109 ns | 325.3 to 334.3 MHz |
| ss, 100 °C, 1.60 V | −3.990 ns | +0.879 ns | 111.2 to 114.6 MHz |

The slow corner misses 200 MHz, exactly as the course reference design does. Hold is tightest at ff and setup at ss, as theory predicts. The skew column of `make corners` (0.263 to 0.285 ns) includes the 0.25 ns clock uncertainty of the SDC, so the real skew is about 0.01 to 0.035 ns, and `signoff_summary` reports 0.022 ns.

<p align="center">
  <img src="docs/images/timing_by_corner.png" width="720" alt="Timing by corner, make corners output">
</p>

### 9.4 Timing closure history

<p align="center">
  <img src="docs/images/p4_timing_closure.png" width="900" alt="Timing closure run by run">
</p>

| Run | Change | Setup WNS, tt |
|---|---|---|
| A | Phase 3 CPU with the course UART, default flow | −0.136 ns |
| A + D | delay oriented synthesis (`SYNTH_STRATEGY DELAY 1`) | +1.142 ns, but 14 % more cells |
| C | early decode of the register fields | +0.277 ns |
| FA | new UART with the interrupt really connected | −0.139 ns |
| FB | interrupt may be taken during a stall | −0.008 ns |
| FC | early decode of `RETI`, `WFI` and `HLT` as well | +0.188 ns |
| LibreLane 3.0.17 | same RTL, the signoff tool | +0.180 ns |

Runs A to FC used OpenLane 2. Run FA was the key lesson: in run C the `irq` input was still tied to 0, so synthesis removed the whole interrupt logic and the timing looked better than it really was. The RTL fixes were chosen over delay oriented synthesis because they reach the target without paying 14 % more area.

### 9.5 Against the reference design

| Metric | Course reference | This design |
|---|---|---|
| CPU | 3 clocks, no interrupts | 5 stage pipeline, interrupts, `WFI` |
| Die | 178.64 × 189.36 µm (0.0338 mm²) | 207.88 × 218.60 µm (0.0454 mm²) |
| Setup WNS, tt | +0.784 ns | +0.180 ns |
| Setup WNS, ss | −2.919 ns | −3.990 ns |
| Throughput | 77.8 MIPS | 129.1 MIPS |
| Signoff | all targets met | all targets met |

---

## 10. Design decisions

| Decision | Alternative rejected | Reason |
|---|---|---|
| reuse the Phase 3 CPU | the 3 clock reference CPU, or the Phase 2 CPU | 1.66 times the throughput, memory mapped I/O and interrupts already verified, and its lockstep regression makes changes safe |
| add a 1 byte THR | write the shifter directly | frames leave back to back, and the CPU finishes the boot message 1.5 µs before the line does |
| level `irq` | a pulse | no pending latch is needed, and no request is lost while `IE = 0` |
| sticky error flags with write 1 to clear | silent loss | software sees every overrun and framing error, and clearing one never touches the others |
| keep the first byte on overrun | overwrite with the newest | unread data is never destroyed |
| `armed` flag after a frame | accept a start bit at once | a line held low (break or broken wire) cannot create garbage bytes |
| reset synchronizer | the raw pin on every flip-flop | all flip-flops leave reset in the same clock |
| `set_false_path` on `rst_n` and `uart_rx` | time them as synchronous inputs | both enter a synchronizer, so the pin to first flip-flop path has no timing meaning |
| early decode in IF | delay oriented synthesis | closes timing without 14 % more area and keeps CPI at 1.607 |
| take interrupts during a stall or over a taken branch | wait until the stall ends | the interrupt stays precise (the instruction in ID is squashed and runs again after `RETI`), and the interrupt logic leaves the critical loop |
| ROM as a generated `case` table | `$readmemh` | synthesis and LEC need no data file |
| judge timing after routing | judge it on the synthesized netlist | pre layout STA has no buffer trees and is 3.4 ns too pessimistic here |

---

## 11. Lessons learned

1. **A tied off input can hide a whole block.** With `irq` tied to 0, synthesis deleted the interrupt logic and the timing looked good. Timing results are only valid for the logic that is really connected.
2. **Read the path, not only the number.** The −3.259 ns before layout looked alarming, but the path started at one weak flip-flop with a fanout of 186. Three quick STA cases showed that buffering, not the design, was the problem.
3. **Move logic to the stage that has time.** Early decode used the spare time of IF instead of making ID faster, and gained timing without changing a single cycle of behavior.
4. **A test that never failed proves nothing.** Mutation testing found 2 holes in a testbench that already had more than 1,000 passing checks.

---

## 12. Repository structure

```text
src/                 RTL, one module per file (prog_rom.v is generated)
  risc8_uart_top.v     chip top
  reset_sync.v         reset synchronizer
  uart8_cpu_if.v       UART registers, THR, flags, irq
  uart_tx.v, uart_rx.v transmitter, receiver
  cpu_top.v ...        Phase 3 CPU, predecode_register.v, irq_unit.v, data_ram.v, prog_rom.v
tb/                  tb_risc8_uart (course), tb_risc8_uart_irq, tb_uart8_cpu_if,
                     tb_cpu_top, tb_reset_sync, tb_basys3
programs/            boot_echo.asm (polling), boot_echo_irq.asm (interrupt), listings
bench/               CPI benchmark
constraints/         risc8_uart.sdc
config.json          LibreLane configuration
fpga/                Basys 3 wrapper and XDC
scripts/             synthesis, STA, LEC, GLS, flow, assembler, mutation, schematics,
                     signoff summary, Vivado project (vivado_project.tcl)
waves/               GTKWave save files
schematics/          Yosys and netlistsvg schematics of the main blocks
layout/              GDS, metrics, signoff summary, timing by corner, image
reports/             simulation, synthesis, STA, LEC, GLS and mutation reports
results/             synthesized and routed netlists
phase3_regression/   Phase 3 SoC with the Phase 4 CPU changes, 25 testbenches
docs/                project report and run guide (EN, VI), images/
```

---

## 13. How to run

**Requirements.** Vivado 2018.3 or newer for the simulation sets. On Ubuntu (WSL works): Icarus Verilog 12, GTKWave, Python 3, Docker, and LibreLane in a Python virtual environment with the sky130A PDK installed by `ciel`.

**Vivado**, from the Tcl console:

```tcl
cd {C:/path/to/p4_risc8_uart_asic_SE203519}
source scripts/vivado_project.tcl
p4_sim sim_uart      ;# one set: sim_rst, sim_uart, sim_cpu, sim_1, sim_irq, sim_basys3, sim_gls, sim_p3_*
p4_sim_all           ;# all 10 sets and a summary table
```

**Simulation on Ubuntu:**

```bash
make sim_all         # the 6 Phase 4 testbenches, one PASS or FAILED line each
make sim             # course testbench
make sim_jitter      # course testbench with a jittery clock
make sim_p3          # Phase 3 regression
make cpi             # CPI benchmark
make mutation        # mutation testing of the UART testbench
make wave_uart       # VCD of the UART testbench for the uart_*.gtkw files
make schem           # schematics with Yosys and netlistsvg
gtkwave sim/tb_risc8_uart.vcd waves/03_byte_in_irq.gtkw &
```

**Synthesis, STA, LEC and GLS** run inside the LibreLane container, which has no `make`, so the scripts are called directly:

```bash
source ~/ll-venv/bin/activate
librelane --dockerized          # opens a shell in the container
bash scripts/run_synth.sh       # synthesis
bash scripts/run_sta.sh         # course STA (tt)
bash scripts/run_sta_fmax.sh    # STA at tt, ss, ff with Fmax
bash scripts/run_sta_repair.sh  # the 3 cases of section 9.2
bash scripts/run_sta_jitter.sh  # clock uncertainty sweep
bash scripts/run_lec.sh         # equivalence check
bash scripts/run_gls.sh         # gate level simulation
exit
```

**Physical design**, back in Ubuntu with the virtual environment active:

```bash
make flow TAG=ll_run1   # runs: librelane --dockerized --run-tag ll_run1 config.json
make summary            # signoff table of the last run
make corners            # timing by corner with Fmax
make png                # layout image from the GDS
```

If the scripts cannot find the liberty file, check `make check_env`. Recent versions of `ciel` keep the PDK under `~/.ciel/ciel/sky130/versions/<hash>/` without a `~/.ciel/sky130A` link, and the Makefile and scripts then search for the file themselves.

---

## 14. Documentation

| Document | Content |
|---|---|
| `docs/P4_Report_EN_SE203519.pdf` | project report: theory, architecture, every submodule, the reason for each choice, and every step of the flow with its results |
| `docs/P4_Report_VI_SE203519.pdf` | the same report in Vietnamese |
| `docs/P4_Run_Guide_v2_EN_SE203519.pdf` | step by step run guide for Vivado, Ubuntu and LibreLane, with an FAQ |
| `docs/P4_Run_Guide_v2_VI_SE203519.pdf` | the same run guide in Vietnamese |
| `waves/README_uart_waves.md` | guide to the UART waveform views, with the time of every test step |
| `phase3_regression/README.md` | how the Phase 3 regression was adapted to the Phase 4 CPU |

---

**Author:** Vu Quoc Anh (SE203519), GUVI × HCLTech VLSI Design Program
