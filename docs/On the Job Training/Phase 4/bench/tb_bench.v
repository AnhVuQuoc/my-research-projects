// =============================================================================
// File        : tb_bench.v
// Module      : tb_bench
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Measures CPI of the pipelined CPU (Phase 3 cpu_top with the P4
//               changes, phase3_regression/rtl/cpu) on bench.asm. Counts clock
//               cycles from reset release to HLT, retired instructions
//               (wb_valid), and the cycles lost to each hazard. Checks the
//               program result (R6 = 170, R4 = 216).
//               CPI = cycles / retired instructions
// =============================================================================
`timescale 1ns / 1ps
module tb_bench;
  reg clk = 0, rst = 1;
  always #2.5 clk = ~clk;
  wire [7:0] pc, alu, wbd, wd; wire [15:0] ins; wire z, c, h, cs, we; wire [3:0] a;
  cpu_top #(.PROGRAM_FILE("bench.mem")) CPU (.clk(clk), .rst(rst), .pc_out(pc), .instr_out(ins),
    .alu_out(alu), .wb_data_out(wbd), .zero_out(z), .carry_out(c), .halted(h), .irq(1'b0),
    .io_cs(cs), .io_we(we), .io_addr(a), .io_wdata(wd), .io_rdata(8'h00));
  integer cyc = 0, ret = 0, lu = 0, fl = 0, br = 0;
  always @(posedge clk) if (!rst && !h) begin
    cyc = cyc + 1;
    if (CPU.wb_valid)       ret = ret + 1;
    if (CPU.load_use_stall) lu  = lu + 1;
    if (CPU.flag_stall)     fl  = fl + 1;
    if (CPU.pc_sel)         br  = br + 1;
  end
  initial begin
    #12 rst = 0;
    wait (h); repeat (5) @(posedge clk);
    $display("cycles %0d, retired %0d, CPI %0.3f", cyc, ret, cyc * 1.0 / ret);
    $display("lost cycles: load-use %0d, flag stall %0d, taken branches %0d", lu, fl, br);
    if (CPU.RF.r6 == 8'd170 && CPU.RF.r4 == 8'd216)
      $display("PASS: tb_bench (Vu Quoc Anh, SE203519) R6 = 170, R4 = 216");
    else
      $display("FAILED: tb_bench (Vu Quoc Anh, SE203519) R6 = %0d, R4 = %0d", CPU.RF.r6, CPU.RF.r4);
    $finish;
  end
endmodule
