// =============================================================================
// File        : uart_rx.v
// Module      : uart_rx
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519), from the course reference uart_rx
// Job         : UART receiver, 8N1.
//               1. rx is asynchronous: a 2-FF synchronizer gives rx_sync.
//               2. IDLE waits for a falling edge (armed = line was high).
//               3. START waits half a bit and checks the line again: still 0
//                  means a real start bit, 1 means a glitch (back to IDLE).
//                  From here every sample is taken in the middle of a bit.
//               4. DATA takes 8 samples, 1 bit apart, LSB first.
//               5. STOP samples the stop bit. 1: done pulses with the byte.
//                  0: ferr pulses (framing error), the byte is dropped, and
//                  armed stays 0 until the line goes high again, so a line
//                  held low (break) does not start false frames.
// P4 changes  : ferr output (the reference dropped bad frames silently);
//               falling-edge start detection with the armed flag; counter
//               width $clog2(CLKS_PER_BIT) instead of 16.
// Parameter   : CLKS_PER_BIT  clocks per UART bit
// Ports       :
//   clk          in   clock
//   rst_n        in   active-low reset (synchronized)
//   rx           in   serial input, idle high, asynchronous
//   data  [7:0]  out  received byte, valid when done = 1
//   done         out  1-clock pulse: a frame with a good stop bit arrived
//   ferr         out  1-clock pulse: a frame with a bad stop bit arrived
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module uart_rx #(
    parameter CLKS_PER_BIT = 1736
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        done,
    output reg        ferr
);

    localparam CW = (CLKS_PER_BIT > 1) ? $clog2(CLKS_PER_BIT) : 1;
    localparam [CW-1:0] LAST = CLKS_PER_BIT - 1;
    localparam [CW-1:0] HALF = (CLKS_PER_BIT - 1) / 2;
    localparam S_IDLE = 2'd0, S_START = 2'd1, S_DATA = 2'd2, S_STOP = 2'd3;

    // ---- 2-FF synchronizer (resets to the idle level 1) ----------------------
    reg rx_meta, rx_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end
        else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    // ---- receive FSM -----------------------------------------------------------
    reg [1:0]    state;
    reg [CW-1:0] clk_cnt;
    reg [2:0]    bit_idx;
    reg [7:0]    shreg;
    reg          armed;                                   // 1 = line seen high in IDLE

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state   <= S_IDLE;
            clk_cnt <= {CW{1'b0}};
            bit_idx <= 3'd0;
            shreg   <= 8'h00;
            data    <= 8'h00;
            done    <= 1'b0;
            ferr    <= 1'b0;
            armed   <= 1'b0;
        end
        else begin
            done <= 1'b0;
            ferr <= 1'b0;
            case (state)
                S_IDLE: begin
                    clk_cnt <= {CW{1'b0}};
                    if (rx_sync)
                        armed <= 1'b1;
                    else if (armed) begin                 // falling edge: start bit
                        armed <= 1'b0;
                        state <= S_START;
                    end
                end
                S_START: begin
                    if (clk_cnt == HALF) begin            // middle of the start bit
                        clk_cnt <= {CW{1'b0}};
                        bit_idx <= 3'd0;
                        if (!rx_sync)
                            state <= S_DATA;
                        else begin
                            state <= S_IDLE;              // glitch, not a start bit
                            armed <= 1'b1;
                        end
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
                S_DATA: begin
                    if (clk_cnt == LAST) begin            // middle of a data bit
                        clk_cnt <= {CW{1'b0}};
                        shreg   <= {rx_sync, shreg[7:1]}; // LSB first
                        if (bit_idx == 3'd7)
                            state <= S_STOP;
                        else
                            bit_idx <= bit_idx + 3'd1;
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
                default: begin                            // S_STOP
                    if (clk_cnt == LAST) begin            // middle of the stop bit
                        clk_cnt <= {CW{1'b0}};
                        state   <= S_IDLE;
                        if (rx_sync) begin                // good stop bit
                            data  <= shreg;
                            done  <= 1'b1;
                            armed <= 1'b1;
                        end
                        else
                            ferr  <= 1'b1;                // framing error, armed stays 0
                    end
                    else
                        clk_cnt <= clk_cnt + 1'b1;
                end
            endcase
        end
    end

endmodule

`default_nettype wire
