// =============================================================================
// File        : uart_tx.v
// Module      : uart_tx
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519), from the course reference uart_tx
// Job         : UART transmitter, 8 data bits, no parity, 1 stop bit (8N1).
//               Frame on the wire (LSB first):
//                 idle = 1 | start = 0 | d0 .. d7 | stop = 1 | idle = 1
//               One bit lasts CLKS_PER_BIT clocks (clock frequency / baud).
//               tx comes straight from a flip-flop (no glitches on the pin).
//               start is accepted only in IDLE (uart8_cpu_if never pulses it
//               while busy = 1).
// P4 change   : the bit counter is $clog2(CLKS_PER_BIT) bits wide, not 16
//               (11 bits for 1736): 5 fewer flip-flops, a narrower compare.
// Parameter   : CLKS_PER_BIT  clocks per UART bit (1736 = 200 MHz / 115200)
// Ports       :
//   clk          in   clock
//   rst_n        in   active-low reset (synchronized), tx = 1 in reset
//   start        in   1-clock pulse: send data
//   data  [7:0]  in   byte to send, sampled when start = 1
//   tx           out  serial output
//   busy         out  1 while a frame is on the wire
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module uart_tx #(
    parameter CLKS_PER_BIT = 1736
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    input  wire [7:0] data,
    output reg        tx,
    output wire       busy
);

    localparam CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam [CW-1:0] LAST = CLKS_PER_BIT - 1;
    localparam S_IDLE = 2'd0, S_START = 2'd1, S_DATA = 2'd2, S_STOP = 2'd3;

    reg [1:0]    state;
    reg [CW-1:0] clk_cnt;
    reg [2:0]    bit_idx;
    reg [7:0]    shreg;

    wire bit_done = (clk_cnt == LAST);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= S_IDLE;
            clk_cnt <= {CW{1'b0}};
            bit_idx <= 3'd0;
            shreg   <= 8'h00;
            tx      <= 1'b1;
        end
        else begin
            case (state)
                S_IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= {CW{1'b0}};
                    if (start) begin
                        shreg <= data;
                        state <= S_START;
                    end
                end
                S_START: begin
                    tx <= 1'b0;                               // start bit
                    if (bit_done) begin
                        clk_cnt <= {CW{1'b0}};
                        bit_idx <= 3'd0;
                        state   <= S_DATA;
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
                S_DATA: begin
                    tx <= shreg[0];                           // LSB first
                    if (bit_done) begin
                        clk_cnt <= {CW{1'b0}};
                        shreg   <= {1'b0, shreg[7:1]};
                        if (bit_idx == 3'd7)
                            state <= S_STOP;
                        else
                            bit_idx <= bit_idx + 3'd1;
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
                default: begin                                // S_STOP
                    tx <= 1'b1;                               // stop bit
                    if (bit_done) begin
                        clk_cnt <= {CW{1'b0}};
                        state   <= S_IDLE;
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
            endcase
        end
    end

    assign busy = (state != S_IDLE);

endmodule

`default_nettype wire
