// =============================================================================
// File        : data_ram.v
// Module      : data_ram
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : 16 x 8-bit data RAM built from flip-flops (no SRAM macro).
//               Synchronous write, combinational read, no reset (RAM contents
//               are undefined after power-up, as in a real SRAM).
// Ports       :
//   clk          in   clock
//   we           in   1 = write wdata to addr at the rising edge
//   addr  [3:0]  in   word address
//   wdata [7:0]  in   write data
//   rdata [7:0]  out  read data, combinational from addr
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module data_ram (
    input  wire       clk,
    input  wire       we,
    input  wire [3:0] addr,
    input  wire [7:0] wdata,
    output wire [7:0] rdata
);

    reg [7:0] mem [0:15];

    always @(posedge clk) begin
        if (we)
            mem[addr] <= wdata;
    end

    assign rdata = mem[addr];

endmodule

`default_nettype wire
