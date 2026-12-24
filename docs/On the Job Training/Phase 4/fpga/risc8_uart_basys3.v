// =============================================================================
// File        : risc8_uart_basys3.v
// Module      : risc8_uart_basys3
// Project     : Phase 4, RISC-8 + UART, FPGA prototype on Digilent Basys 3
// Author      : Vu Quoc Anh (SE203519)
// Job         : Board wrapper around the unchanged chip top risc8_uart_top.
//               The same RTL that goes to sky130 runs on the Artix-7, so the
//               firmware can be tried with a real serial terminal before
//               tape-out. Differences from the ASIC are only here:
//               1. clock 100 MHz (Basys 3 oscillator) instead of 200 MHz, so
//                  CLKS_PER_BIT = 100,000,000 / 115,200 = 868
//               2. reset from button btnC (active high) -> rst_n = ~btnC.
//                  The button is asynchronous and bounces, which reset_sync
//                  inside the chip already handles (assert async, release
//                  on a clock edge). A bounce only resets the chip again.
//               3. UART through the on-board FTDI USB-UART bridge (RsRx, RsTx)
//               4. LEDs: led[0] = halted, led[1] = RX activity, led[2] = TX
//                  activity (each stretched to about 84 ms so the eye sees a
//                  byte), led[15] = heartbeat (about 1.5 Hz, clock alive)
// Use         : program the board, open a terminal at 115200 8N1 on the
//               board's COM port, press btnC: "OK!" appears, then every key
//               typed is echoed back.
// Ports       :
//   clk          in   100 MHz oscillator (W5)
//   btnC         in   center button, reset (U18)
//   RsRx         in   serial data from the PC (B18)
//   RsTx         out  serial data to the PC (A18)
//   led [15:0]   out  status LEDs
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module risc8_uart_basys3 (
    input  wire        clk,
    input  wire        btnC,
    input  wire        RsRx,
    output wire        RsTx,
    output wire [15:0] led
);

    localparam CLKS_PER_BIT = 868;                       // 100 MHz / 115200

    wire halted;

    risc8_uart_top #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_chip (
        .clk     (clk),
        .rst_n   (~btnC),
        .uart_rx (RsRx),
        .uart_tx (RsTx),
        .halted  (halted)
    );

    // ---- LED helpers (board only, not part of the ASIC) --------------------
    reg [25:0] beat = 26'd0;                             // 2^26 / 100 MHz = 0.67 s per half period
    reg [22:0] rx_led = 23'd0, tx_led = 23'd0;           // 2^23 / 100 MHz = 84 ms
    reg        rx_q = 1'b1, tx_q = 1'b1;

    always @(posedge clk) begin
        beat <= beat + 26'd1;
        rx_q <= RsRx;                                    // only for the LED, not the data path
        tx_q <= RsTx;
        rx_led <= (!rx_q) ? {23{1'b1}} : (rx_led != 0 ? rx_led - 23'd1 : 23'd0);
        tx_led <= (!tx_q) ? {23{1'b1}} : (tx_led != 0 ? tx_led - 23'd1 : 23'd0);
    end

    assign led = {beat[25], 12'b0, (tx_led != 0), (rx_led != 0), halted};

endmodule

`default_nettype wire
