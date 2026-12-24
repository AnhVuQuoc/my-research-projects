// =============================================================================
// File        : risc8_uart_top.v
// Module      : risc8_uart_top
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Chip top. The Phase 3 5-stage pipelined CPU (cpu_top) with its
//               I/O page at 0xF0..0xFF and its interrupt input, connected to
//               the UART peripheral uart8_cpu_if (8N1).
//               Pins and memory map are those of the course reference design,
//               so the course testbench, SDC and flow scripts are reused.
//
//   Memory map (data space)
//     0x00..0x0F  RAM, 16 bytes (inside cpu_top)
//     0xF0        TXDATA  W   byte to send (into the TX holding register)
//     0xF1        STATUS  R   [0] TX full ("busy")  [1] RX valid  [2] TX active
//                             [3] RX overrun  [4] framing error  [5] TX overrun
//                         W   write 1 to bits 3..5 clears them
//     0xF2        RXDATA  R   received byte, reading clears RX valid
//     0xF3        IRQ_EN  R/W [0] RX valid  [1] TX empty  [2] error
//     others      read 0, stores ignored
//   0xF0..0xF2 bits 0 and 1 are the course map; the rest is added (uart8_cpu_if).
//   The UART interrupt drives the CPU irq input (vector 0x10).
//
//   Reset: the pin rst_n goes through reset_sync. The UART blocks use the
//   synchronized active-low reset, the CPU (synchronous, active high) uses
//   its inverse.
// Parameter   : CLKS_PER_BIT  clock frequency / baud (1736 = 200 MHz / 115200)
// Ports       :
//   clk          in   system clock
//   rst_n        in   asynchronous active-low reset (pin)
//   uart_rx      in   serial input, idle high, asynchronous
//   uart_tx      out  serial output, idle high
//   halted       out  1 after the CPU executes HLT
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module risc8_uart_top #(
    parameter CLKS_PER_BIT = 1736
)(
    input  wire clk,
    input  wire rst_n,
    input  wire uart_rx,
    output wire uart_tx,
    output wire halted
);

    // ---- reset --------------------------------------------------------------
    wire rst_n_sync;
    wire rst = ~rst_n_sync;

    reset_sync u_rst (
        .clk        (clk),
        .rst_n      (rst_n),
        .rst_n_sync (rst_n_sync)
    );

    // ---- CPU ------------------------------------------------------------------
    wire       io_cs, io_we;
    wire [3:0] io_addr;
    wire [7:0] io_wdata;
    wire [7:0] io_rdata;
    wire       irq;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0]  pc_out, alu_out, wb_data_out;
    wire [15:0] instr_out;
    wire        zero_out, carry_out;
    /* verilator lint_on UNUSEDSIGNAL */

    cpu_top #(.IO_ENABLE(1), .IO_PAGE(4'hF), .IRQ_VECTOR(8'h10)) u_cpu (
        .clk         (clk),
        .rst         (rst),
        .pc_out      (pc_out),
        .instr_out   (instr_out),
        .alu_out     (alu_out),
        .wb_data_out (wb_data_out),
        .zero_out    (zero_out),
        .carry_out   (carry_out),
        .halted      (halted),
        .irq         (irq),
        .io_cs       (io_cs),
        .io_we       (io_we),
        .io_addr     (io_addr),
        .io_wdata    (io_wdata),
        .io_rdata    (io_rdata)
    );

    // ---- UART peripheral on the I/O page ---------------------------------
    uart8_cpu_if #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart (
        .clk     (clk),
        .rst_n   (rst_n_sync),
        .cs      (io_cs),
        .we      (io_we),
        .addr    (io_addr),
        .wdata   (io_wdata),
        .rdata   (io_rdata),
        .irq     (irq),
        .uart_rx (uart_rx),
        .uart_tx (uart_tx)
    );

endmodule

`default_nettype wire
