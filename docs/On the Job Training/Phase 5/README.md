# Phase 5: An 8 bit RISC SoC on an AXI4-Lite Bus, from RTL to GDSII and the PYNQ-Z2

![RTL](https://img.shields.io/badge/RTL-Verilog%202001-blue)
![Bus](https://img.shields.io/badge/bus-AXI4--Lite%20%2B%20APB-blue)
![PDK](https://img.shields.io/badge/PDK-SkyWater%20sky130A-blue)
![Flow](https://img.shields.io/badge/flow-LibreLane%203.0.17-blue)
![Signoff](https://img.shields.io/badge/signoff-100%20MHz%2C%20all%209%20corners%2C%205%25%20derate-brightgreen)
![Physical](https://img.shields.io/badge/DRC%20%7C%20LVS%20%7C%20antenna-0%20%7C%200%20%7C%200-brightgreen)
![LEC](https://img.shields.io/badge/LEC-1%2C062%2F1%2C062-brightgreen)
![Formal](https://img.shields.io/badge/formal-2%20real%20bugs%20found-orange)
![Board](https://img.shields.io/badge/PYNQ--Z2-tested%20at%20100%20MHz-brightgreen)

**Author:** Vu Quoc Anh (SE203519)<br>
**Program:** GUVI × HCLTech VLSI Design Program, Capstone 5

This project joins three of my earlier designs into one system on chip around a standard AMBA bus. The 5 stage pipelined CPU of Phase 4, the Timer and SAR ADC of Phase 3 and the UART of Phase 4 now talk over AXI4-Lite, with an APB bridge for the slow peripherals. Around them I added what a real SoC needs: a second bus master (a DMA), an arbiter, error responses, a bus timeout that cuts off a dead slave, an interrupt controller and a clock gate for the CPU.

The same RTL goes two ways. It is taken from Verilog to a GDSII layout on SkyWater 130 nm with LibreLane and signs off at 100 MHz at **all 9 process, voltage and temperature corners, with a 5 % timing derate**. It also runs on a PYNQ-Z2 board, where the ARM processor drives it from a Python notebook, and the board gives the same CPI as the RTL simulation.

<p align="center">
  <img src="docs/images/layout.png" width="500" alt="Final layout of risc8_soc_top in KLayout">
  <br>
  <em>The signoff layout <code>run_r37</code> in KLayout: 357.22 × 367.94 µm, 22,129 cell instances.</em>
</p>

---

## Table of contents

1. [Highlights](#1-highlights)
2. [Where this phase fits](#2-where-this-phase-fits)
3. [System architecture](#3-system-architecture)
4. [The CPU and its data port](#4-the-cpu-and-its-data-port)
5. [The bus fabric: three ideas that make it safe and fast](#5-the-bus-fabric-three-ideas-that-make-it-safe-and-fast)
6. [Peripherals, DMA, interrupts and clock gating](#6-peripherals-dma-interrupts-and-clock-gating)
7. [Firmware](#7-firmware)
8. [Verification](#8-verification)
9. [Physical design and signoff](#9-physical-design-and-signoff)
10. [The PYNQ-Z2 board](#10-the-pynq-z2-board)
11. [Design decisions](#11-design-decisions)
12. [Lessons learned](#12-lessons-learned)
13. [Limits and next steps](#13-limits-and-next-steps)
14. [Repository structure](#14-repository-structure)
15. [How to run](#15-how-to-run)
16. [Documentation](#16-documentation)

---

## 1. Highlights

| Area | Result |
|---|---|
| Timing | 100 MHz at all 9 corners. Worst setup +0.842 ns (slow corner, Fmax 109.2 MHz), worst hold +0.121 ns (fast corner) |
| Timing with 5 % derate | setup +0.265 ns, hold +0.088 ns, still positive at all 9 corners |
| Physical checks | DRC (router, Magic, KLayout) 0, LVS 0, antenna 0, max slew, capacitance and fanout 0 at every corner |
| Function of the final netlist | gate level simulation with SDF delays PASS at tt and ss. LEC 1,062 of 1,062 points equivalent |
| CPU | 146,104 lockstep checks against an ISA model, 400 random programs with interrupts, 0 errors |
| Bus | formal proofs of the arbiter (unbounded) and the interconnect (30 clocks) found **2 real bugs** that simulation had missed |
| Power | clock gating the CPU saves 18.2 % (7.24 to 5.92 mW, routed netlist, real firmware activity) |
| Board | PYNQ-Z2 at 100 MHz: ADC codes exact, active CPI 1.99 (RTL also 1.99), CPU asleep 83.5 % of the time |
| Layout tool bug | an input swap by the resizer that changes the logic yet passes LVS, caught by gate level simulation and a checker script |

---

## 2. Where this phase fits

Phase 5 is an integration, not a restart. Each earlier phase gave a verified block and its testbenches, and those testbenches still run on every change.

```mermaid
flowchart LR
    P1["Phase 1<br/>4 bit pipeline<br/>forwarding, ISA model"] --> P2["Phase 2<br/>8 bit RISC core<br/>16 instructions,<br/>Python assembler"]
    P2 --> P3["Phase 3<br/>interrupts, WFI,<br/>Timer + SAR ADC + FIFO,<br/>UVM and SVA"]
    P3 --> P4["Phase 4<br/>early decode, UART,<br/>Sky130 at 200 MHz"]
    P4 --> P5["<b>Phase 5</b><br/>AXI4-Lite + APB SoC,<br/>DMA, formal, 9 corner<br/>signoff, PYNQ-Z2"]
    style P5 fill:#fdf0d5,stroke:#e0a030,stroke-width:2px
```

| Block in Phase 5 | Origin | Change in Phase 5 |
|---|---|---|
| `cpu_core` | P1 pipeline, P2 ISA, P3 interrupts, P4 early decode | generic data port (`dreq`/`ddone`), global freeze while the bus is busy, IF2 stage, `cg_idle` for clock gating |
| ISA model and lockstep test | P1, P2 | aligns interrupts with the instructions in flight, adds random bus waits |
| `asm8.py` | P2 | new programs `p5_main.asm` and `p5_systest.asm` |
| `timer_adc8_top` | P3 | unchanged, behind the `axil2reg8` adapter |
| `uart8_cpu_if` | P4 | unchanged, wrapped as `apb_uart` (registers 4 bytes apart) |
| `reset_sync`, SDC, flow | P4 | reused. Signoff raised from the typical corner to all 9 corners with derate |
| new blocks | Phase 5 | `axil_master`, `axil_arbiter`, `axil_interconnect`, `axil2apb`, `apb_gpio`, `apb_sysctl`, `dma8`, `clock_gate`, `axil_ram`, `amba_checker` |

---

## 3. System architecture

<p align="center">
  <img src="docs/images/soc_block.png" width="900" alt="SoC block diagram">
  <br>
  <em>One clock domain at 100 MHz. Instructions come from a local ROM, so only loads, stores and the DMA use the bus. Colors show where each block comes from.</em>
</p>

### 3.1 Memory map

The CPU has 8 bit addresses. The master zero extends them to 32 bits on the bus.

| Address | Slave | Bus |
|---|---|---|
| `0x00` to `0x0F` | data RAM, 16 bytes | AXI4-Lite |
| `0x10` to `0x1F` | Phase 3 Timer and SAR ADC, 16 registers (`0x1F` is ID = `0xA8`) | AXI4-Lite |
| `0x20` to `0xBF` | hole: the default slave answers DECERR | AXI4-Lite |
| `0xC0`, `0xC4`, `0xC8`, `0xCC` | DMA: SRC, DST, LEN, CTRL/STATUS | APB |
| `0xD0`, `0xD4`, `0xD8`, `0xDC` | SYSCTL: IRQ_STAT, IRQ_EN, ERR_INFO, ERR_ADDR | APB |
| `0xE0`, `0xE4` | GPIO: OUT, IN (read only, a write returns SLVERR) | APB |
| `0xF0`, `0xF4`, `0xF8`, `0xFC` | UART: TXDATA, STATUS, RXDATA, IRQ_EN | APB |

### 3.2 Key design numbers

| Block | Parameter | Value |
|---|---|---|
| CPU | data, registers | 8 bit, 8 registers R0 to R7 |
| | instructions | 16 bit words, 16 opcodes plus EI, DI, RETI, WFI |
| | pipeline | 6 stages: IF1, IF2, ID, EX, MEM, WB, with forwarding |
| | program memory | 256 × 16 bit ROM built from logic |
| | interrupts | 1 vector at `0x10`, EPC, shadow Z and C flags |
| AXI4-Lite | data, address | 32 bit with 4 byte lanes, 8 bit address zero extended |
| | masters | CPU and DMA, round robin |
| | latency of one LD or ST | RAM 3 clocks, Timer/ADC 3 clocks, APB 5 to 7 clocks |
| | errors | DECERR, SLVERR, 32 clock timeout |
| DMA | job | copy 1 to 255 bytes from SRC to DST, 1 AXI read and 1 AXI write per byte |
| ADC | converter | 8 bit SAR, 4 channels, 36 clocks per sample, 97.7 kHz sample rate |
| | FIFO | 8 entries of {channel, code} |
| UART | format | 115,200 baud, 8N1, 868 clocks per bit at 100 MHz |
| Chip | clock, size, power | 100 MHz, 22,129 instances, 357 × 368 µm, 5.92 mW |

### 3.3 Interrupt path

```mermaid
flowchart LR
    T["Timer / ADC"] --> S
    U["UART"] --> S
    E["bus error capture"] --> S
    D["DMA done"] --> S
    S["apb_sysctl<br/>irq = OR (source AND enable)"] -->|irq| G["clock_gate<br/>opens cpu_clk"]
    S -->|irq| C["cpu_core<br/>vector 0x10, EPC,<br/>shadow Z and C"]
```

All 4 sources are level interrupts. The ISR finds the source (from `IRQ_STAT` or the status register of each block) and must clear it before `RETI`, otherwise the CPU is interrupted again at once. The bus error source also records the first failing transfer in `ERR_INFO` and `ERR_ADDR` (address, read or write, which master, which response), much like the fault address register of an ARM core.

---

## 4. The CPU and its data port

<p align="center">
  <img src="docs/images/cpu_datapath.png" width="900" alt="CPU datapath">
  <br>
  <em>The datapath of <code>cpu_core</code>. Black arrows carry data forward, blue arrows carry it backward (forwarding, write back, redirect), orange arrows are control and red is the freeze.</em>
</p>

### 4.1 One signal hides the bus from the CPU

The CPU never sees AXI. In the MEM stage it raises `dreq` with `dwe`, `daddr` and `dwdata`, and waits for `ddone` with `drdata`. While it waits, one signal stops the whole pipeline:

```text
freeze = dreq & ~ddone
```

`freeze` holds the PC, every pipeline register, the flags, the register file write, the halt unit and the interrupt unit, as if the clock had stopped. Any bus latency becomes a longer clock, so the CPU works with any slave speed and was not changed when the bus changed. With 2 extra wait clocks at a slave the CPI grows by only 2 %. Two subtle bugs were found and fixed on the way: a bubble must not overwrite ID/EX during a freeze, and the interrupt unit needs its own hold, otherwise an interrupt is taken twice.

This is how one load travels over the bus:

```mermaid
sequenceDiagram
    participant C as cpu_core (MEM)
    participant M as axil_master
    participant A as arbiter and interconnect
    participant S as slave (RAM)
    C->>M: dreq = 1, dwe = 0, daddr
    Note over C: freeze = 1, pipeline holds
    M->>A: ARVALID, ARADDR = {24'h0, daddr}
    A->>S: decoded and connected in the same clock
    S-->>A: RVALID, RDATA (32 bit word)
    A-->>M: RVALID, RDATA
    M-->>C: ddone = 1, drdata = RDATA lane addr[1:0]
    Note over C: freeze = 0, pipeline moves on
```

A store copies the byte to all 4 lanes (`WDATA = {4{byte}}`) and sets only the strobe of the right lane (`WSTRB = 4'b0001 << addr[1:0]`), so the RAM writes exactly one byte.

### 4.2 Forwarding and the IF2 stage

| Feature | What it buys | What it costs |
|---|---|---|
| Forwarding (from Phase 1) | active CPI 2.53 to 1.98, 28 % faster, 9 points more sleep | a few multiplexers |
| IF2 fetch register (new) | the ROM gets a whole clock, and a place for a future ROM macro | 12 % CPI in the fast test, 7 % with the real UART. Only +0.05 ns of slack at the slow corner |

IF2 is kept, but I report it honestly: it was added before measuring the ROM, and the ROM alone turned out to be longer than the 10 ns period at the slow corner. A register cannot fix a path that is too deep by itself (section 9.3).

---

## 5. The bus fabric: three ideas that make it safe and fast

### 5.1 W before AW, for free

AXI allows a master to send the write data (W) before the write address (AW). My own CPU master always sends them together, so my system test could never see this case. A generic random master in `tb_xbar` showed that the Rev 1 interconnect sent such a W to a stale address and then deadlocked.

| Option | Cost | Chosen |
|---|---|---|
| buffer W until AW arrives | about 37 flip-flops | no |
| hold `WREADY` low until the target is known | 0 flip-flops (AXI lets a slave wait for AW) | yes |

After the fix `tb_xbar` passes 756 writes, 249 of them with W first, and 358 DECERR and 178 SLVERR answers, with 0 protocol errors.

### 5.2 Surviving a dead slave

Without a timeout, a slave that never answers would freeze the CPU forever.

```mermaid
flowchart TD
    A["request accepted<br/>by the interconnect"] --> B{"slave blocking<br/>this clock?"}
    B -- no --> N["normal handshake"]
    B -- yes --> C["count + 1<br/>(clocks where the master stalls are not counted)"]
    C --> D{"count = 32?"}
    D -- no --> B
    D -- yes --> E["answer SLVERR + TIMEOUT flag<br/>record ERR_INFO and ERR_ADDR"]
    E --> F["isolate the slave until reset<br/>later requests get SLVERR at once"]
```

Isolation until reset means a half dead slave can never send a stray late response. In `tb_xbar` 3 slaves are killed on 3 channels and answer SLVERR after 38, 35 and 39 clocks, while the live slaves keep working. Formal proved that every write gets its response within 18 clocks and every read within 12 (with a timeout of 4 in the proof). The proof also found 2 real bugs in this logic, both fixed:

1. W still flowed into a slave that the read path had just isolated.
2. A deadlock: the default slave waited for a W that had already gone to the old slave.

### 5.3 An arbiter with no lost clock

My first arbiter latched the grant and then connected the master, which added 1 clock to every transfer even with a single master (CPI 1.98 to 2.10). The final arbiter connects the combinational choice in the first clock and keeps it as the owner until the response:

```text
wsel = wr_lock ? wr_owner : wr_pick
```

The trap is that after the first clock the multiplexer must follow the owner, or the address would change while VALID is waiting, which breaks AXI. Random traffic met contention only 11 write and 21 read times in 1,200 transfers, so this corner is proven formally:

| Property | Proven |
|---|---|
| P1 at most one master sees READY or a response | for every input (k induction, depth 20) |
| P2 the slave port obeys AXI (no VALID drop) | for every input |
| P3 a response goes only to the owner | for every input |
| P4 the slave port carries only the owner's channels | for every input |
| P5 fairness: a waiting master is served | bounded, 30 clocks |

3 planted mutants are all caught, and a mutant that passes makes the script fail.

---

## 6. Peripherals, DMA, interrupts and clock gating

### 6.1 Reusing old IP without changing its behavior

| Risk | Decision | Measured result |
|---|---|---|
| a wait state repeats a read side effect (FIFO pop, `RX_VALID` clear) | `axil2reg8` makes one 1 clock pulse in the accepting clock. `apb_uart` selects only in the last ACCESS clock | side effects happen exactly once, also with 2 AXI wait clocks |
| the ADC comparator is analog and asynchronous | `CMP_SYNC`, a 2 flip-flop synchronizer (off gives the exact Phase 3 timing) | 1,024 conversions (256 levels × 4 dividers) 100 % correct |
| Rev 1 silently dropped a write on the wrong byte lane | `PSLVERR` on a write without lane 0 | now reported as SLVERR |
| old behavior | 0 lines changed in the UART, only a parameter in the Timer/ADC | Phase 3 and Phase 4 regressions PASS |

### 6.2 Interrupts against polling

Experiment E4 prints the same lines through the real 115,200 baud UART in two ways. One character takes 8,680 clocks. With interrupts the CPU wakes for a few tens of clocks per character and its clock stops in between. Polling keeps it awake.

<p align="center">
  <img src="docs/images/p5_irq_vs_poll.png" width="900" alt="Interrupt against polling">
</p>

### 6.3 DMA

`dma8` is a second master built from the same `axil_master`, with its registers on APB and a done interrupt. In `tb_systest` it copies 4 bytes while the CPU sleeps in `WFI`, and its interrupt wakes the CPU.

<p align="center">
  <img src="docs/images/w_dma_icg.png" width="900" alt="DMA, clock gating and error capture in GTKWave">
  <br>
  <em><code>tb_systest</code>: near 0.8 µs the DMA copies 4 bytes (<code>len</code> 4 to 0) while <code>cg_idle</code> = 1 and <code>cpu_clk</code> stops. After about 2.9 µs <code>HLT</code> stops <code>cpu_clk</code> for good.</em>
</p>

### 6.4 Clock gating

One integrated clock gating cell (`sky130_fd_sc_hd__dlclkp_1`) stops `cpu_clk` while the CPU sleeps in `WFI` or is halted, and opens again on an interrupt. To measure it, the same routed netlist was simulated twice over the same window of real firmware activity, once with the gate as designed and once forced open:

<p align="center">
  <img src="docs/images/p5_power.png" width="760" alt="Power with and without clock gating">
</p>

The savings sit exactly where expected: flip-flops −17.6 %, clock tree −20.6 %, combinational logic unchanged. In the measured window only 28 % of the clock edges reach the CPU core. The vectorless estimate of the flow (19.85 mW) is 3.4 times too high for a chip that sleeps most of the time, which is why power was measured with real activity. The price is a clock gating check in STA, which passes (+1.233 ns setup, +0.872 ns hold).

---

## 7. Firmware

The main program `programs/p5_main.asm` (222 words) is fully interrupt driven. The ISR at `0x10` is short on purpose and uses only registers R5 to R7, so the main program keeps R0 to R4 without any saving:

```mermaid
flowchart TD
    R["<b>reset</b><br/>read ID at 0x1F: 0xA8?<br/>build P5 OK! in RAM"] --> I["<b>set up</b><br/>timer, PWM 25 %, ADC,<br/>interrupts, start the line"]
    I --> W["<b>main loop</b><br/>DI, mailbox full?<br/>no: EI + WFI"]
    W -->|interrupt| A1
    subgraph ISR["ISR at 0x10, three checks in order"]
        A1["UART byte in?<br/>PWM duty = byte / 256"] --> A2["ADC FIFO not empty?<br/>pop, LEDs, mailbox"]
        A2 --> A3["THR empty and line pending?<br/>send next character"]
        A3 --> RET["RETI"]
    end
    RET --> W
    W -->|mailbox full| P["<b>report</b><br/>read switches and buttons,<br/>print A&lt;ch&gt;=&lt;code&gt; on change"]
    P --> W
```

The timer overflow starts each ADC conversion in hardware, and the UART sends one character per "THR empty" interrupt, so the CPU never waits for the line. The race free `DI`, test, `WFI`, `EI` sequence makes sure an interrupt that arrives just before sleeping is never lost. Two buttons create bus errors on purpose: BTN0 reads `0x80` (DECERR from the default slave) and BTN1 writes the read only GPIO IN register (SLVERR from the APB slave).

`programs/p5_systest.asm` tests the system blocks together: a DMA copy while the CPU sleeps, the DMA done interrupt, a captured bus error and the clock gate. It ends with `gpio_out = 0xA5` when every step passed.

---

## 8. Verification

### 8.1 Plan

The rule is that stimulus must be wider than the real system, and the verification itself must be verified. Old buggy RTL must fail the new test, mutants must fail the formal proofs, and STA and timed gate level simulation must agree.

```mermaid
flowchart TB
    U["<b>Unit and regression</b><br/>tb_bus, tb_sar_sync,<br/>Phase 3 and 4 suites"] --> F["<b>Bus fabric</b><br/>tb_xbar: 1,500 random transfers<br/>tb_arb: 2 × 600 transfers"]
    F --> C["<b>CPU</b><br/>lockstep with the ISA model<br/>146,104 checks, random waits"]
    C --> S["<b>System</b><br/>tb_soc, tb_systest,<br/>Python cosimulation"]
    S --> FM["<b>Formal</b><br/>arbiter unbounded,<br/>interconnect BMC 30"]
    FM --> I["<b>Implementation</b><br/>LEC 1,062/1,062,<br/>GLS with SDF at tt and ss"]
    P["<b>amba_checker</b><br/>on 6 AXI ports and APB,<br/>in every test"] -.-> F
    P -.-> C
    P -.-> S
```

### 8.2 Results

<p align="center">
  <img src="docs/images/test_all.png" width="860" alt="make test_all output">
  <br>
  <em><code>make test_all</code>: system, unit, Phase 3 and Phase 4 regression, PYNQ block and Python cosimulation, all PASS.</em>
</p>

| Test | What it does | Result |
|---|---|---|
| `tb_soc` | real firmware: boot, ADC reports, UART, interrupts, bus errors | PASS |
| `tb_cpu_irq` (lockstep) | 400 random programs with random interrupts against the ISA model | 146,104 lockstep checks, 0 errors |
| same with `RAND_WAIT` | random bus waits of 0 to 3 clocks on every access | 146,190 lockstep checks, 0 errors |
| `tb_xbar` | generic random master, all W and AW orders, holes, 3 dead slaves | 1,500 transfers, 0 protocol errors |
| `tb_arb` | 2 random masters through the arbiter | 2 × 600 transfers, PASS |
| `tb_systest` | DMA, interrupts, error capture, clock gate | PASS in 493 clocks, 234 clock edges blocked |
| `tb_sar_sync` | ADC with the comparator synchronizer | 1,024 conversions correct |
| `tb_pynq_core`, `test_cosim.py` | the FPGA block seen from the ARM, the real Python driver against the RTL | PASS |
| Phase 3 regression | Timer, SAR, FIFO, registers, interrupt unit, CPU | all PASS, 0 errors |
| LEC | RTL against the synthesized netlist | 1,062 of 1,062 equivalent |
| GLS with SDF | routed netlist at 10 ns, tt and ss | PASS |

A real bug the lockstep test caught: after IF2 was added, waking from `WFI` saved the wrong return address (888 mismatches). The fix takes the PC of the instruction waiting in IF2 when there is one: `next_pc = f2_valid ? f2_pc : if_pc`.

### 8.3 Formal

Properties are written as assertions with minimal assumptions, then Yosys, yosys-smtbmc and Z3 check them. Slaves are assumed weakly (they may never answer), so a proof cannot pass only because the slave model is too kind.

<p align="center">
  <img src="docs/images/formal.png" width="680" alt="make formal output">
</p>

### 8.4 Experiments

Each experiment runs the same firmware and testbench with one switch changed, so every difference has one cause. The UART lines, ADC codes and error counts must equal the baseline. Only time and counters may change.

<p align="center">
  <img src="docs/images/p5_experiments.png" width="900" alt="Active CPI of each experiment">
</p>

| Run | Switch | Question | Answer |
|---|---|---|---|
| E0 | none | the reference for every other run | CPI 1.98, 57 % asleep |
| E1 | `NO_FORWARDING` | is forwarding needed, and what is it worth? | still correct, CPI 2.53: forwarding is pure performance, worth 28 % |
| E2a, E2b | `APB_WAIT`, `AXI_WAIT` | does everything work if a slave answers 2 clocks late? | yes, CPI only +2 % |
| E3 | all three | do slow factors interact and create a new bug? | no, the costs simply add up |
| E4 | TX by interrupt or polling | how much does the firmware style matter? | 84 % against 60 % asleep, 2.2 times less bus traffic |
| E5 | `REG_DONE` | is a registered bus response worth 1 clock per transfer? | +6 % CPI for +0.11 ns, kept as an option |

<p align="center">
  <img src="docs/images/w_decerr.png" width="760" alt="DECERR in GTKWave">
  <br>
  <em>A read of the hole at <code>0x80</code>: the default slave answers DECERR and the error is captured. All 17 waveform views are listed in <code>waves/INDEX.md</code>.</em>
</p>

---

## 9. Physical design and signoff

### 9.1 Flow

```mermaid
flowchart TB
    subgraph IMP["Implementation (PnR SDC: 8.5 ns, fanout 9)"]
        direction LR
        A["RTL, SDC,<br/>config.json"] --> B["synthesis<br/>Yosys, DELAY 2"] --> C["floorplan<br/>util 50 %"] --> D["power grid<br/>met4/met5"] --> E["placement<br/>timing driven"] --> F["CTS<br/>3 clock trees"] --> G["routing<br/>+ antenna repair"]
    end
    subgraph SIG["Signoff (SDC: 10 ns, fanout 10)"]
        direction LR
        H["extraction<br/>SPEF min, nom, max"] --> I["STA<br/>9 corners"] --> J["DRC × 2, LVS,<br/>GDSII"] --> K["my own checks<br/>derate, skew, fanout,<br/>pin swaps, GLS + SDF"]
    end
    IMP --> SIG
```

Two SDC files are used. During place and route the clock is 8.5 ns and the fanout limit is 9, which leaves margin for what the tool cannot see yet. Signoff uses the real 10 ns clock and the course fanout limit of 10. LibreLane 3.0.17 is deterministic, so every run changed exactly one setting and every criterion was read again after each run.

### 9.2 Signoff criteria, fixed before the results

| Check | Where | Target |
|---|---|---|
| setup and hold WNS and TNS | 9 corners | ≥ 0 and = 0 |
| the same with a 5 % on chip variation derate | 9 corners | ≥ 0 |
| max slew, max capacitance | 9 corners | 0 violations |
| max fanout (course SDC) | signoff | 0 (limit 10) |
| DRC of router, Magic and KLayout, LVS, antenna | layout | 0 |
| function of the final netlist | GLS with SDF | PASS at tt and ss |
| clock skew, clock gating slack | tt, ss, ff | information |

The 9 corners are 3 PVT corners (ss at 100 °C and 1.60 V, tt at 25 °C and 1.80 V, ff at −40 °C and 1.95 V) times 3 RC corners (min, nom, max). The course default graded timing only at tt. The Phase 5 brief asks every corner to pass, so I traced each threshold to its source document first and never moved one after seeing a failure.

### 9.3 Why the slow corner failed at first

The worst path of an early layout ran from the PC register through the logic ROM into the IF2 register. At the slow corner the 4 OR gates of the ROM alone took 4.84 ns, and the path missed by 1.534 ns. The launch and capture clocks differed by only 0.005 ns, so skew was not the cause. Moving a register (IF2) cannot help such a path, the logic has to become shallower. Synthesis for delay builds balanced trees of stronger cells, and a lower utilization leaves room for the resizer to upsize them.

Reading the path names also exposed a hidden problem: the worst path once ended at a flip-flop `instr[3]` that does not exist in my RTL. Yosys had read the `case` ROM as a memory and merged the PC register into it. Rewriting the ROM as a one hot word line decoder with an OR plane per bit (generated by `asm8.py`) removed 16 flip-flops, cut power by 13 % and stayed equivalent in LEC.

### 9.4 Timing closure, run by run

<p align="center">
  <img src="docs/images/p5_timing_closure.png" width="900" alt="Timing closure at max_ss">
</p>

| Lever | Δ slack at max_ss | Comment |
|---|---|---|
| IF2 stage (architecture) | +0.05 ns | costs 12 % CPI |
| registered done (architecture) | +0.11 ns | costs 6 % CPI |
| PnR at 8.5 ns + DELAY 2 synthesis + 50 % utilization | +2.01 ns | the real cause was logic depth. Die +26 % |
| 10 resizer settings (55 % slew and cap margin, no `buf_1`, repair after global route) | +0.39 ns | slew and cap violations go to 0 |
| stop forcing the CTS cluster size | +0.14 ns | the CPU clock tree is balanced again |
| PnR SDC max fanout 9 | +0.19 ns | |
| hard CTS clusters of 10 within 50 µm | −0.27 ns | fixes the leaf fanout, the root still drives 16 |
| buffers every 40 µm along the H tree | +0.19 ns | the root no longer drives 16, max fanout 0 |

The architecture changes gave the least, because they moved where a register sits while the problem was how deep the ROM is. The +2.01 ns row combines three settings that I have not measured one by one. Runs r33 to r37 then tune the clock tree, one setting per run.

### 9.5 Clock tree

| Problem | What I measured | Fix |
|---|---|---|
| the CPU clock passes the clock gate and forms a second tree | LibreLane already balances both trees to 0.072 ns. A second, always on gate made it worse (0.173 ns) | keep the second gate as an option, off by default |
| imbalance inside the CPU tree | CPU branch spread 0.176 ns, root branch 0.041 ns. The log blamed a forced cluster size (CTS-0205) | remove that one setting: spread 0.044 ns, derated slack −0.016 to +0.125 ns |
| fanout rule against balance | free clusters let a leaf buffer drive up to 16 flip-flops. Hard clusters fixed the leaves but the root still drove 16 | a buffer every 40 µm along the branches: every register path has exactly 6 buffers, fanout violations 0 |

Final trees in `run_r37`: `clk_regs` with 761 sinks and 126 buffers at depth 6, `cpu_clk` with 255 sinks and 47 buffers at depth 4 to 5.

### 9.6 Final signoff: `run_r37`

<p align="center">
  <img src="docs/images/signoff_summary.png" width="760" alt="make summary output for run_r37">
</p>

| Check | Value | Worst corner | Verdict |
|---|---|---|---|
| setup WNS | +0.842 ns | max_ss | PASS |
| hold WNS | +0.121 ns | min_ff | PASS |
| setup with 5 % derate | +0.265 ns | max_ss | PASS |
| hold with 5 % derate | +0.088 ns | min_ff | PASS |
| setup and hold TNS | 0 and 0 | 9 corners | PASS |
| max slew, cap, fanout violations | 0, 0, 0 | 9 corners | PASS |
| DRC: router, Magic, KLayout | 0, 0, 0 | | PASS |
| LVS, antenna | 0, 0 | | PASS |
| GLS with SDF at 10 ns | PASS | tt and ss | PASS |
| pin swaps that change the logic | 0 of 24 | | PASS |
| pins above 90 % of the slew or cap limit | 0 | ss | margin |

Fmax at the slow corner is 1 / (10 − 0.842 ns) = 109.2 MHz, and 102.7 MHz with the derate.

<p align="center">
  <img src="docs/images/timing_derate.png" width="760" alt="Setup and hold at 9 corners with and without derate">
  <br>
  <em><code>make derate</code>: setup and hold at all 9 corners without and with the 5 % derate. The columns without derate must match the flow's <code>metrics.json</code> within 0.005 ns, or the summary refuses to grade.</em>
</p>

For information, the flip-flop to flip-flop clock skew is 0.190 ns at tt, 0.334 ns at ss and 0.129 ns at ff. Skew is already inside every slack above, so it is printed but not graded.

### 9.7 A check that LVS cannot do

An earlier layout of this project failed gate level simulation although RTL simulation, LEC, DRC and LVS all passed. The resizer of OpenROAD 2023-07 had swapped the `A_N` and `B` inputs of `and2b_1` cells, which it treated as equivalent. On an asymmetric cell this changes the logic (`~A_N & B` becomes `~B & A_N`), and LVS cannot see it, because it compares the layout with the already changed netlist. `scripts/pin_swap_check.py` now compares the netlist before and after the resizer and evaluates the liberty function of every swapped cell over all input combinations. On `run_r37` it finds 24 swaps, and none of them changes the logic.

---

## 10. The PYNQ-Z2 board

`fpga/p5_pynq_core.v` wraps the unchanged `risc8_soc` as an AXI4-Lite slave of the Zynq ARM core:

```mermaid
flowchart LR
    PY["Python notebook<br/>p5_soc.py"] --> ARM["Zynq ARM (PS)"]
    ARM -- "AXI4-Lite MMIO" --> HR["host registers<br/>CTRL, STATUS, VIN,<br/>counters, UART FIFOs"]
    HR --> SOC["risc8_soc<br/>(same RTL as the chip)"]
    IMEM["program RAM 256 × 16<br/>(rewritable from Python)"] --> SOC
    AFE["analog front end emulator<br/>ch0, ch1 from Python,<br/>ch2 = PWM through RC,<br/>ch3 = triangle"] <--> SOC
    VU["virtual UART<br/>(or PMOD JA)"] <--> SOC
    SOC --> IO["LEDs, switches,<br/>buttons"]
```

The board has no 8 bit DAC and comparator, so an emulator inside the FPGA plays the analog part while the SAR controller of Phase 3 runs for real. A program can be loaded into the program RAM from Python without a new bitstream.

| Test | Measured on the board |
|---|---|
| clock | 100.0 MHz measured (build clock 100 MHz). Also boots at 50, 25 and 12.5 MHz |
| boot | `P5 OK!`, `A0=077`, the same lines as gate level simulation |
| ADC at 5 voltages | 038, 077, 128, 193, 248: 0 LSB from the expected codes |
| PWM from a UART byte | duty = byte / 256 exactly, 5 of 5 (RX interrupt, the ISR writes the timer compare) |
| loopback through the RC filter (channel 2) | 032, 061, 125, 190, 239: at most 3 LSB low. 125 and 190 equal the RTL test |
| counters over 1 s | 100.2 M clocks, 8.32 M instructions, 103,484 interrupts |
| sleep and CPI | CPU asleep 83.5 %, active CPI 1.99 (RTL cosimulation 1.99) |
| bus error | a read of `0x80` sets `bus_err`, a reset clears it (DECERR) |
| new program | `led_count` (8 words) loaded and run without a new bitstream |

<p align="center">
  <img src="docs/images/pynq_transfer_curve.png" width="480" alt="ADC transfer curve on the board">
  <br>
  <em>VIN0 swept in 128 steps from Python, code read back from <code>gpio_out</code>: a straight line from 0 to 254.</em>
</p>

The lost clocks per instruction on the board split into freeze 0.51 (waiting for the bus), flush 0.26 (branches, the price of IF2) and stall 0.21 (hazards).

---

## 11. Design decisions

| Decision | Alternative rejected | Reason |
|---|---|---|
| generic data port and a global freeze | an AXI state machine inside the MEM stage | the CPU works with any slave latency and did not change when the bus did |
| ROM as a decoder and OR plane | a `case` table | the tool stopped inventing a merged PC register, 16 fewer flip-flops, −13 % power |
| arbiter connects its choice in the first clock | latch the grant first | no lost clock per transfer (CPI 1.98 instead of 2.10) |
| hold `WREADY` low until the target is known | buffer W | handles W before AW with 0 extra flip-flops |
| timeout counts only clocks where the slave blocks | count every clock | a slow master never gets a healthy slave isolated |
| isolate a timed out slave until reset | retry it | no stray late responses, later requests get SLVERR at once |
| interrupts and `WFI` | polling | 84 % asleep instead of 60 %, 2.2 times less bus traffic |
| one clock gate on the CPU tree | gate every block, or none | −18.2 % power with a single cell and a passing gating check |
| keep IF2 | remove it | the signoff was verified with it, and a ROM macro will need it |
| signoff at all 9 corners with derate | tt only, as in Phase 4 | the Phase 5 brief asks every corner to pass |
| fix timing with implementation settings | change the RTL again | the architecture changes gave the least. Logic depth was the problem |

---

## 12. Lessons learned

1. **Measure first, then change the design.** I added IF2 to fix the slow corner and gained 0.05 ns. Timing the ROM alone would have taken 5 minutes and shown that the ROM itself was too slow.
2. **Read the timing report, not only the number.** A worst path that ended at a flip-flop my RTL does not have showed that Yosys had moved the PC into the ROM.
3. **Test what your design never does.** My CPU always sends AW and W together, so my own tests could not find the W before AW deadlock. A random master found it at once, and formal proofs found 2 more bugs.
4. **Set the rules before the results.** I fixed the signoff criteria first. When timing failed I changed the flow settings, never the thresholds.
5. **Clean DRC and LVS do not prove the function.** Only gate level simulation found the pin swap that changed the logic.
6. **A result on one tool may not transfer to another.** Two Rev 3 fixes that helped on OpenLane 2 gave nothing on LibreLane 3, the signoff tool.

---

## 13. Limits and next steps

| What is not done yet | What I would do next |
|---|---|
| The program ROM is built from logic. It limits the slow corner, takes about a quarter of the die, and timing closure made the die 26 % larger | replace it with a memory macro. IF2 is already the right place for it |
| No functional coverage percentage yet, and the interconnect proof covers 30 clocks, not all time. Its model assumes AW and W together, so W before AW is covered by simulation only | add functional coverage and an unbounded proof of the interconnect |
| The bus and peripherals are always clocked and use about 75 % of the remaining power | gate their clocks too |
| Signoff uses a flat 5 % derate, no signal integrity and no IR drop in timing. GLS runs without timing checks | add these checks when the tools allow |
| On the PYNQ-Z2 the analog front end is emulated. The PMOD UART, the ILA capture and the SLVERR button were not tried on the board | feed a real voltage to the ADC, use a USB-UART on PMOD JA, capture one AXI transfer with the ILA |
| The main firmware does not use the DMA yet, and there is no DFT | use the DMA for the UART, add scan |

---

## 14. Repository structure

```text
src/            RTL of the chip
                  cpu_core.v (with fetch_register.v for IF2), prog_rom.v (generated)
                  axil_master, axil_arbiter, axil_interconnect, axil_ram, axil2reg8, axil2apb
                  axil_tadc.v (Phase 3 Timer/ADC), apb_uart.v (Phase 4 UART), apb_gpio.v
                  apb_sysctl.v, dma8.v, clock_gate.v, risc8_soc.v, risc8_soc_top.v
programs/       p5_main.asm, p5_systest.asm, p5_polltx.asm (experiment E4), led_count.asm
tb/             tb_soc, tb_bus, tb_xbar, tb_arb, tb_systest, tb_sar_sync, tb_pynq_core,
                tb_cosim, amba_checker, axil_rand_master
formal/         fv_arbiter.v, fv_xbar.v
regression/     Phase 3 and Phase 4 regression, run on the Phase 5 copies of the files
constraints/    signoff SDC (10 ns), PnR SDC (8.5 ns, fanout 9), pin order
config*.json    LibreLane configurations. config.json = config_r37.json (signoff)
fpga/           p5_pynq_core.v, pynq_z2.xdc, build_pynq.tcl
python/         p5_soc.py (board driver), p5_demo.ipynb, test_cosim.py
scripts/        assembler, signoff summary, derate, skew, fanout, pin swap and slew checks,
                GLS with SDF, power with VCD, proof bundle
waves/          17 GTKWave views with pictures and INDEX.md
schematics/     RTL schematics of all 42 modules and the block diagrams, INDEX.md
proof/          signoff proof bundles (make proof), run_r37_snapshot/
reports/        every run, corner table, check and log
docs/           Study Guide (EN, VI), Run Guide and Quick Reference (VI), images/
```

---

## 15. How to run

**Requirements.** Ubuntu (WSL works) with Icarus Verilog, GTKWave, Python 3, Yosys, yosys-smtbmc and Z3 for the formal checks, Docker, and LibreLane 3.0.17 in a Python virtual environment with the sky130A PDK installed by `ciel`. Vivado for the PYNQ-Z2 bitstream.

**Simulation and verification:**

```bash
make rom          # assemble the firmware into src/prog_rom.v and fpga/firmware.mem
make sim          # whole chip: "PASS: tb_soc, P5 SoC system test"
make test_all     # system, unit, regression, PYNQ block, Python cosimulation
make systest      # DMA, interrupts, error capture, clock gate
make formal       # arbiter and interconnect proofs, mutants must fail
make exp          # experiments E0 to E5
make waves        # all waveform pictures, or: make shot VIEW=<name>
make schematic    # RTL schematics, or: make schematic MODS="cpu_core axil_master"
```

**Physical design** (LibreLane, with the virtual environment active):

```bash
make flow_final TAG=run_r37        # signoff configuration (config.json)
make summary RUN=runs/run_r37      # graded signoff table
make corners RUN=runs/run_r37      # timing at 9 corners
make proof RUN=runs/run_r37        # every signoff proof in one folder with INDEX.md
```

Inside the LibreLane tool shell (`librelane --dockerized`):

```bash
make derate RUN=runs/run_r37       # 9 corners with a 5 % derate
make skew RUN=runs/run_r37         # flip-flop skew per clock branch
make slew_margin RUN=runs/run_r37  # pins near the slew and cap limits at ss
make gls_sdf RUN=runs/run_r37 CORNER=max_ss_100C_1v60
```

**PYNQ-Z2:**

```bash
vivado -mode batch -source fpga/build_pynq.tcl
```

Copy `fpga/overlay/p5_soc.bit`, `fpga/overlay/p5_soc.hwh`, `python/p5_soc.py`, `python/p5_demo.ipynb`, `scripts/asm8.py` and the `programs/` folder into one folder on the board (for example `/home/xilinx/jupyter_notebooks/p5/`), open the notebook at `http://<board IP>:9090` and run the cells in order.

---

## 16. Documentation

| Document | Content |
|---|---|
| `docs/P5_Study_Guide_EN_SE203519.pdf` | the full design story: theory, every block, every decision with its numbers, the timing closure, and interview questions for RTL, verification, STA and PD roles |
| `docs/P5_Study_Guide_VI_SE203519.pdf` | the same guide in Vietnamese |
| `docs/P5_Run_Guide_VI_SE203519.pdf` | step by step run guide from simulation to signoff and the board |
| `docs/P5_Quick_Reference_VI_SE203519.pdf` | every command from A to Z with its expected output |
| `waves/INDEX.md` | what each waveform view shows |
| `schematics/INDEX.md` | the schematic of each module |
| `proof/run_r37_snapshot/INDEX.md` | one evidence line per signoff check |

---

**Author:** Vu Quoc Anh (SE203519), GUVI × HCLTech VLSI Design Program
