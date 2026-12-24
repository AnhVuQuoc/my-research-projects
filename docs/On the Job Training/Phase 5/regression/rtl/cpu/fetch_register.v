// =============================================================================
// File        : fetch_register.v
// Module      : fetch_register
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Stage       : IF1/IF2 pipeline register (Rev 2)
// Job         : Registers the word that the instruction ROM returns for the
//               PC, so the ROM read gets a whole clock of its own:
//                 IF1 : PC -> ROM            (this register captures the word)
//                 IF2 : word -> predecode    -> IR + predecode register
//               Before Rev 2 the ROM, the predecode and the IR input MUX were
//               one path, the worst setup path at the ss corner.
//               Priority: (1) rst or flush -> slot empty (valid 0),
//               (2) load = 1 -> capture word, address and valid = 1,
//               (3) load = 0 -> hold (stall, halt, sleep or bus freeze).
//               The word and the address have no reset: only valid does.
//               A slot with valid = 0 is never copied into the IR.
// Ports       :
//   clk, rst                in   clock, synchronous reset
//   load                    in   1 = the PC moves on this clock: capture
//   flush                   in   1 = wrong path (taken branch, interrupt, RETI)
//   instruction_in  [15:0]  in   word from the ROM at pc_in
//   pc_in           [7:0]   in   the PC
//   instruction_out [15:0]  out  word in IF2
//   pc_out          [7:0]   out  its address
//   valid_out               out  1 = real word, 0 = empty slot
// =============================================================================
`default_nettype none

module fetch_register (
    input  wire        clk,
    input  wire        rst,
    input  wire        load,
    input  wire        flush,
    input  wire [15:0] instruction_in,
    input  wire [7:0]  pc_in,
    output reg  [15:0] instruction_out,
    output reg  [7:0]  pc_out,
    output reg         valid_out
);

    always @(posedge clk) begin
        if (rst || flush) valid_out <= 1'b0;
        else if (load)    valid_out <= 1'b1;
    end

    // datapath part: no reset, a plain enable flip-flop
    always @(posedge clk) begin
        if (load) begin
            instruction_out <= instruction_in;
            pc_out          <= pc_in;
        end
    end

endmodule

`default_nettype wire
