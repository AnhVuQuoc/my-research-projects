# Schematics, Phase 5 RISC8 AXI4-Lite SoC (Vu Quoc Anh, SE203519)

Made by scripts/make_schematic.sh from src/*.v (Yosys: proc, opt, wreduce).
<m>.svg/.png: netlistsvg (gate style). <m>_graph.svg/.png: Yosys show (block graph).
Sub-modules stay as boxes, so each picture shows one level of the hierarchy.

## 0_block_diagrams

Block diagrams of the guides (Graphviz, WaveDrom). <name>.png has Vietnamese labels, <name>_en.png English labels.

- `apb_transfer` | [EN](./0_block_diagrams/apb_transfer_en.png) | [VI](./0_block_diagrams/apb_transfer.png)
- `axi_channels` | [EN](./0_block_diagrams/axi_channels_en.png) | [VI](./0_block_diagrams/axi_channels.png)
- `axi_handshake` | [EN](./0_block_diagrams/axi_handshake_en.png) | [VI](./0_block_diagrams/axi_handshake.png)
- `fsm_bridge` | [EN](./0_block_diagrams/fsm_bridge_en.png) | [VI](./0_block_diagrams/fsm_bridge.png)
- `fsm_master` | [EN](./0_block_diagrams/fsm_master_en.png) | [VI](./0_block_diagrams/fsm_master.png)
- `fw_flow` | [EN](./0_block_diagrams/fw_flow_en.png) | [VI](./0_block_diagrams/fw_flow.png)
- `pynq_sys` | [EN](./0_block_diagrams/pynq_sys_en.png) | [VI](./0_block_diagrams/pynq_sys.png)
- `rtl2gds` | [EN](./0_block_diagrams/rtl2gds_en.png) | [VI](./0_block_diagrams/rtl2gds.png)
- `run_order` | [EN](./0_block_diagrams/run_order_en.png) | [VI](./0_block_diagrams/run_order.png)
- `soc_block` | [EN](./0_block_diagrams/soc_block_en.png) | [VI](./0_block_diagrams/soc_block.png)
- `verif_flow` | [EN](./0_block_diagrams/verif_flow_en.png) | [VI](./0_block_diagrams/verif_flow.png)

## 1_chip_top

- `risc8_soc_top` | [graph](./1_chip_top/risc8_soc_top_graph.png) | [netlistsvg](./1_chip_top/risc8_soc_top.png)

## 2_soc

- `risc8_soc` | [graph](./2_soc/risc8_soc_graph.png) | [netlistsvg](./2_soc/risc8_soc.png)

## 3_cpu

- `alu` | [graph](./3_cpu/alu_graph.png) | [netlistsvg](./3_cpu/alu.png)
- `control_unit` | [graph](./3_cpu/control_unit_graph.png) | [netlistsvg](./3_cpu/control_unit.png)
- `cpu_core` | [graph](./3_cpu/cpu_core_graph.png) | [netlistsvg](./3_cpu/cpu_core.png)
- `ex_mem_register` | [graph](./3_cpu/ex_mem_register_graph.png) | [netlistsvg](./3_cpu/ex_mem_register.png)
- `fetch_register` | [graph](./3_cpu/fetch_register_graph.png) | [netlistsvg](./3_cpu/fetch_register.png)
- `flag_register` | [graph](./3_cpu/flag_register_graph.png) | [netlistsvg](./3_cpu/flag_register.png)
- `forwarding_unit` | [graph](./3_cpu/forwarding_unit_graph.png) | [netlistsvg](./3_cpu/forwarding_unit.png)
- `halt_unit` | [graph](./3_cpu/halt_unit_graph.png) | [netlistsvg](./3_cpu/halt_unit.png)
- `hazard_unit` | [graph](./3_cpu/hazard_unit_graph.png) | [netlistsvg](./3_cpu/hazard_unit.png)
- `id_ex_register` | [graph](./3_cpu/id_ex_register_graph.png) | [netlistsvg](./3_cpu/id_ex_register.png)
- `instruction_register` | [graph](./3_cpu/instruction_register_graph.png) | [netlistsvg](./3_cpu/instruction_register.png)
- `irq_unit` | [graph](./3_cpu/irq_unit_graph.png) | [netlistsvg](./3_cpu/irq_unit.png)
- `mem_wb_register` | [graph](./3_cpu/mem_wb_register_graph.png) | [netlistsvg](./3_cpu/mem_wb_register.png)
- `mux2` | [graph](./3_cpu/mux2_graph.png) | [netlistsvg](./3_cpu/mux2.png)
- `mux3` | [graph](./3_cpu/mux3_graph.png) | [netlistsvg](./3_cpu/mux3.png)
- `predecode_register` | [graph](./3_cpu/predecode_register_graph.png) | [netlistsvg](./3_cpu/predecode_register.png)
- `program_counter` | [graph](./3_cpu/program_counter_graph.png) | [netlistsvg](./3_cpu/program_counter.png)
- `register_file` | [graph](./3_cpu/register_file_graph.png) | [netlistsvg](./3_cpu/register_file.png)

## 4_axi_dma

- `axil2apb` | [graph](./4_axi_dma/axil2apb_graph.png) | [netlistsvg](./4_axi_dma/axil2apb.png)
- `axil2reg8` | [graph](./4_axi_dma/axil2reg8_graph.png) | [netlistsvg](./4_axi_dma/axil2reg8.png)
- `axil_arbiter` | [graph](./4_axi_dma/axil_arbiter_graph.png) | [netlistsvg](./4_axi_dma/axil_arbiter.png)
- `axil_interconnect` | [graph](./4_axi_dma/axil_interconnect_graph.png) | [netlistsvg](./4_axi_dma/axil_interconnect.png)
- `axil_master` | [graph](./4_axi_dma/axil_master_graph.png) | [netlistsvg](./4_axi_dma/axil_master.png)
- `axil_ram` | [graph](./4_axi_dma/axil_ram_graph.png) | [netlistsvg](./4_axi_dma/axil_ram.png)
- `axil_tadc` | [graph](./4_axi_dma/axil_tadc_graph.png) | [netlistsvg](./4_axi_dma/axil_tadc.png)
- `clock_gate` | [graph](./4_axi_dma/clock_gate_graph.png) | [netlistsvg](./4_axi_dma/clock_gate.png)
- `dma8` | [graph](./4_axi_dma/dma8_graph.png) | [netlistsvg](./4_axi_dma/dma8.png)

## 5_apb

- `apb_gpio` | [graph](./5_apb/apb_gpio_graph.png) | [netlistsvg](./5_apb/apb_gpio.png)
- `apb_regs8` | [graph](./5_apb/apb_regs8_graph.png) | [netlistsvg](./5_apb/apb_regs8.png)
- `apb_sysctl` | [graph](./5_apb/apb_sysctl_graph.png) | [netlistsvg](./5_apb/apb_sysctl.png)
- `apb_uart` | [graph](./5_apb/apb_uart_graph.png) | [netlistsvg](./5_apb/apb_uart.png)

## 6_periph

- `prog_rom` | [graph](./6_periph/prog_rom_graph.png) | [netlistsvg](./6_periph/prog_rom.png)
- `reset_sync` | [graph](./6_periph/reset_sync_graph.png) | [netlistsvg](./6_periph/reset_sync.png)
- `sar_adc_ctrl` | [graph](./6_periph/sar_adc_ctrl_graph.png) | [netlistsvg](./6_periph/sar_adc_ctrl.png)
- `sync_fifo` | [graph](./6_periph/sync_fifo_graph.png) | [netlistsvg](./6_periph/sync_fifo.png)
- `timer8` | [graph](./6_periph/timer8_graph.png) | [netlistsvg](./6_periph/timer8.png)
- `timer_adc8_top` | [graph](./6_periph/timer_adc8_top_graph.png) | [netlistsvg](./6_periph/timer_adc8_top.png)
- `uart8_cpu_if` | [graph](./6_periph/uart8_cpu_if_graph.png) | [netlistsvg](./6_periph/uart8_cpu_if.png)
- `uart_rx` | [graph](./6_periph/uart_rx_graph.png) | [netlistsvg](./6_periph/uart_rx.png)
- `uart_tx` | [graph](./6_periph/uart_tx_graph.png) | [netlistsvg](./6_periph/uart_tx.png)
