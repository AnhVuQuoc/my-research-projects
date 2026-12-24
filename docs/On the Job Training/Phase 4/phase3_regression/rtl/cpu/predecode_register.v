// =============================================================================
// File        : predecode_register.v
// Module      : predecode_register
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Stage       : IF/ID pipeline register, beside the IR (timing fix, NEW in P4)
// Job         : Holds the register-read fields of the instruction in ID, decoded
//               one stage early (in IF, from the ROM word). Same control as the
//               IR, so the two registers always describe the same instruction:
//               (1) rst or flush -> 0 (the decode of 0000 = NOP),
//               (2) ir_load = 1 -> capture, (3) ir_load = 0 -> hold (stall).
//               Why: in Phase 3 the hazard check started with the decode of
//               the IR (ra / rb select MUX, uses_a / uses_b). Post-route STA
//               showed IR -> decode -> compare with ex_rd -> stall -> PC / IR
//               as the worst path. Decoding in IF moves that MUX and its
//               fanout buffer out of the loop: the compare starts at a flop.
//               Second iteration: RETI and WFI are 16-bit codes (opcode 0 plus
//               a 12-bit system field). Their compare fed reti_go / take ->
//               redirect -> PC, the next worst path, so RETI, WFI and HLT are
//               decoded early too.
// Ports       :
//   clk, rst         in   clock, synchronous reset
//   ir_load          in   1 = capture, 0 = hold (= ~stall)
//   flush            in   1 = clear (taken branch, halt, interrupt redirect)
//   ra_in, rb_in     in   [2:0] registers read on port A / B (decoded in IF)
//   uses_a_in        in   1 = the instruction reads port A
//   uses_b_in        in   1 = the instruction reads port B
//   is_bz_in         in   1 = BZ
//   is_bnz_in        in   1 = BNZ
//   is_reti_in, is_wfi_in, is_hlt_in   in   RETI / WFI / HLT (front-end control)
//   ra, rb, uses_a, uses_b, is_bz, is_bnz, is_reti, is_wfi, is_hlt
//                    out  the same, for the ID stage
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module predecode_register (
    input  wire       clk,
    input  wire       rst,
    input  wire       ir_load,
    input  wire       flush,
    input  wire [2:0] ra_in,
    input  wire [2:0] rb_in,
    input  wire       uses_a_in,
    input  wire       uses_b_in,
    input  wire       is_bz_in,
    input  wire       is_bnz_in,
    input  wire       is_reti_in,
    input  wire       is_wfi_in,
    input  wire       is_hlt_in,
    output reg  [2:0] ra,
    output reg  [2:0] rb,
    output reg        uses_a,
    output reg        uses_b,
    output reg        is_bz,
    output reg        is_bnz,
    output reg        is_reti,
    output reg        is_wfi,
    output reg        is_hlt
);

    always @(posedge clk) begin
        if (rst || flush) begin
            ra     <= 3'd0;
            rb     <= 3'd0;
            uses_a <= 1'b0;
            uses_b <= 1'b0;
            is_bz  <= 1'b0;
            is_bnz <= 1'b0;
            is_reti <= 1'b0;
            is_wfi  <= 1'b0;
            is_hlt  <= 1'b0;
        end
        else if (ir_load) begin
            ra     <= ra_in;
            rb     <= rb_in;
            uses_a <= uses_a_in;
            uses_b <= uses_b_in;
            is_bz  <= is_bz_in;
            is_bnz <= is_bnz_in;
            is_reti <= is_reti_in;
            is_wfi  <= is_wfi_in;
            is_hlt  <= is_hlt_in;
        end
    end

endmodule

`default_nettype wire
