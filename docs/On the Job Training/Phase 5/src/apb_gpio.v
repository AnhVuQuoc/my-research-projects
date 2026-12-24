// =============================================================================
// File        : apb_gpio.v
// Module      : apb_gpio
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519). Course apb_gpio (P5 Lab Manual,
//               Part F) plus an input register for the PYNQ-Z2 buttons and
//               switches (NEW).
// Job         : 8 output pins and 8 input pins as an APB slave.
//   Registers (offset from 0xE0):
//     0xE0 OUT  R/W  gpio_out[7:0] (LEDs)
//     0xE4 IN   R    gpio_in[7:0] after a 2 flip-flop synchronizer (NEW)
//     other words    read 0, writes ignored, PSLVERR = 1 (no register there)
//   PREADY is always 1: every transfer takes the minimum 2 APB clocks.
// Ports       : APB slave; gpio_out[7:0] out; gpio_in[7:0] in (asynchronous)
// =============================================================================
`default_nettype none

module apb_gpio (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] paddr,                       // only [3:2] is used
    input  wire [31:0] pwdata,                      // only [7:0] is used
    input  wire [3:0]  pstrb,                       // only [0] is used
    /* verilator lint_on UNUSEDSIGNAL */
    output wire [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    output reg  [7:0]  gpio_out,
    input  wire [7:0]  gpio_in
);

    wire hit_out = (paddr[3:2] == 2'd0);
    wire hit_in  = (paddr[3:2] == 2'd1);

    // ---- outputs ----
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            gpio_out <= 8'h00;
        else if (psel && penable && pwrite && hit_out && pstrb[0])
            gpio_out <= pwdata[7:0];
    end

    // ---- inputs: pins are asynchronous, so 2 flip-flops first (as uart_rx) ----
    reg [7:0] in_meta, in_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin in_meta <= 8'h00; in_sync <= 8'h00; end
        else        begin in_meta <= gpio_in; in_sync <= in_meta; end
    end

    assign prdata  = hit_out ? {24'h0, gpio_out} : hit_in ? {24'h0, in_sync} : 32'h0;
    assign pready  = 1'b1;
    // Rev 2 (P5 review): a write to OUT without byte lane 0 (0xE1..0xE3) is now
    // refused with PSLVERR (rev 1 dropped it silently), the same rule as apb_uart.
    assign pslverr = psel && penable && !((hit_out && (!pwrite || pstrb[0])) || (hit_in && !pwrite));

endmodule

`default_nettype wire
