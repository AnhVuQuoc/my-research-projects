// =============================================================================
// File        : risc8_soc_top.v
// Module      : risc8_soc_top
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : The P5 ASIC chip (top of synthesis and LibreLane):
//                 reset_sync (Phase 4) + risc8_soc + prog_rom (generated ROM).
//               The reset pin is asynchronous; reset_sync asserts at once and
//               releases on a clock edge, so every flip-flop of the SoC leaves
//               reset in the same clock (the course design uses the raw pin).
// Pins        :
//   clk, rst_n           in   100 MHz clock, reset (active low, asynchronous)
//   uart_rx, uart_tx     in/out  115200 baud, 8N1
//   gpio_out[7:0]        out  LEDs;  gpio_in[7:0] in: buttons/switches
//   pwm_out              out  timer PWM
//   adc_sample, adc_ch[1:0], adc_dac[7:0]  out  to the analog front end
//   adc_cmp              in   comparator output from the analog front end
//   irq_out, bus_err, halted  out  status
// =============================================================================
`default_nettype none

module risc8_soc_top #(
    parameter CLKS_PER_BIT = 868                    // 100 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire [7:0] gpio_out,
    input  wire [7:0] gpio_in,
    output wire       pwm_out,
    output wire       adc_sample,
    output wire [1:0] adc_ch,
    output wire [7:0] adc_dac,
    input  wire       adc_cmp,
    output wire       irq_out,
    output wire       bus_err,
    output wire       halted
);

    wire        rst_n_sync;
    wire [7:0]  pc;
    wire [15:0] instr;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        d_retire, d_freeze, d_stall, d_flush, d_sleep;   // testbench counters
    /* verilator lint_on UNUSEDSIGNAL */

    wire        clk_aon;                            // Rev 3: always on clock branch (u_soc)

    reset_sync u_rst (
        .clk        (clk_aon),
        .rst_n      (rst_n),
        .rst_n_sync (rst_n_sync)
    );

    prog_rom u_rom (
        .addr (pc),
        .data (instr)
    );

    risc8_soc #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_soc (
        .clk (clk), .rst_n (rst_n_sync),
        .imem_addr (pc), .imem_data (instr),
        .uart_rx (uart_rx), .uart_tx (uart_tx),
        .gpio_out (gpio_out), .gpio_in (gpio_in),
        .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (adc_cmp),
        .irq_out (irq_out), .bus_err (bus_err), .halted (halted),
        .dbg_retire (d_retire), .dbg_freeze (d_freeze), .dbg_stall (d_stall),
        .dbg_flush (d_flush), .dbg_sleep (d_sleep),
        .clk_aon (clk_aon)
    );

endmodule

`default_nettype wire
