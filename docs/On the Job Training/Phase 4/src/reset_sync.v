// =============================================================================
// File        : reset_sync.v
// Module      : reset_sync
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Reset synchronizer: asynchronous assert, synchronous deassert.
//               rst_n from the pin can fall at any time: both flip-flops clear
//               at once (no clock needed). When the pin rises, a 1 shifts
//               through 2 flip-flops, so rst_n_sync rises on a clock edge, 2
//               edges later. A metastable first stage has 1 clock to settle.
//               The rest of the chip therefore sees a reset release that is
//               synchronous to clk, and recovery/removal are checked by STA
//               on every flip-flop that rst_n_sync drives.
// Ports       :
//   clk          in   clock
//   rst_n        in   asynchronous active-low reset from the pin
//   rst_n_sync   out  active-low reset, deasserts on a clock edge
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module reset_sync (
    input  wire clk,
    input  wire rst_n,
    output wire rst_n_sync
);

    reg ff1, ff2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ff1 <= 1'b0;
            ff2 <= 1'b0;
        end
        else begin
            ff1 <= 1'b1;
            ff2 <= ff1;
        end
    end

    assign rst_n_sync = ff2;

endmodule

`default_nettype wire
