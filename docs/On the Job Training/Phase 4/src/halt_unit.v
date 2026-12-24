// =============================================================================
// File        : halt_unit.v
// Module      : halt_unit
// Project     : 8-bit RISC CPU, 5-stage pipeline (8-bit upgrade of the 4-bit CPU)
// Author      : Vu Quoc Anh (SE203519)
// Course      : Phase 1 Capstone, Lecturer: Shivashish Pal
// Stage       : ID (front-end control)
// Job         : NEW. Implements HLT and owns the 2 front-end controls:
//               halt         = halted OR (HLT in ID and not stalled)
//               pc_en        = (NOT stall AND NOT halt) OR redirect
//                              (PC holds, except that an interrupt entry or
//                              RETI always loads the PC; P4 change)
//               if_id_flush  = branch_flush OR halt OR redirect
//               halted is set at the edge after HLT leaves ID and stays 1 until
//               reset. HLT itself and every older instruction continue and
//               retire: the pipeline DRAINS. A wrong-path HLT can never halt the
//               CPU, because wrong-path words are flushed before they reach ID.
// Ports       :
//   clk, rst           in   clock, synchronous reset (clears halted)
//   id_is_hlt          in   HLT is in ID
//   stall              in   from hazard_unit
//   branch_flush       in   taken branch (control_unit flush)
//   halted             out  1 = CPU halted (debug output)
//   halt, pc_en, if_id_flush   out  see Job
// Connections : instance HALT in cpu_top; tested by tb_halt_unit
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module halt_unit (
    input  wire clk,
    input  wire rst,
    input  wire id_is_hlt,
    input  wire stall,
    input  wire branch_flush,
    input  wire take,           // interrupt taken: HLT in ID is squashed (NEW)
    input  wire sleep,          // WFI: hold the front end (NEW)
    input  wire redirect,       // interrupt or RETI: empty IF/ID (NEW)
    output reg  halted,
    output wire halt,
    output wire pc_en,
    output wire if_id_flush
);

    wire hlt_now = id_is_hlt & ~stall & ~take;

    always @(posedge clk) begin
        if (rst)          halted <= 1'b0;
        else if (hlt_now) halted <= 1'b1;   // stays 1 until reset
    end

    assign halt        = halted | hlt_now | sleep;
    assign pc_en       = (~stall & ~halt) | redirect;   // P4: an interrupt may be taken during a stall
    assign if_id_flush = branch_flush | halt | redirect;

endmodule

`default_nettype wire
