// =============================================================================
// File        : tb_reset_sync.v
// Module      : tb_reset_sync
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Self-checking testbench for reset_sync (asynchronous assert,
//               synchronous release through 2 flip-flops).
//   Part 1  directed: power-up, assert in the middle of a clock cycle (output
//           must fall at once, no clock edge), release in the middle of a
//           cycle (output must rise exactly on the 2nd rising edge), assert
//           again while running, a short low glitch on rst_n.
//   Part 2  random: 300 random assert / release times with sub-nanosecond
//           offsets, checked against an independent model: after rst_n
//           rises, rst_n_sync = 1 from the 2nd rising clock edge on, and 0
//           at any time rst_n is 0.
//   Always  rst_n_sync may only rise at a rising clock edge (never between
//           edges), and must fall within 1 ns of rst_n falling.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_reset_sync;

    reg  clk = 1'b0, rst_n = 1'b0;
    wire rst_n_sync;
    always #5 clk = ~clk;                                // 100 MHz, edges at 5, 15, 25 ns ...

    reset_sync DUT (.clk(clk), .rst_n(rst_n), .rst_n_sync(rst_n_sync));

    integer errors = 0, checks = 0;
    integer edges_since_release = 0;                     // model: rising edges seen with rst_n = 1
    realtime last_posedge = 0.0;

    task fail(input [8*40-1:0] what);
        begin errors = errors + 1; $display("ERROR t=%0t: %0s", $time, what); end
    endtask

    // ---- independent model -------------------------------------------------------
    always @(posedge clk) begin
        last_posedge = $realtime;
        if (rst_n) edges_since_release <= edges_since_release + 1;
    end
    always @(negedge rst_n) edges_since_release <= 0;

    // checked just after every rising edge (outputs settled)
    always @(posedge clk) begin
        #1;
        checks = checks + 1;
        if (rst_n_sync !== ((rst_n && edges_since_release >= 2) ? 1'b1 : 1'b0))
            fail("rst_n_sync differs from the model");
    end

    // ---- timing rules ------------------------------------------------------------
    always @(posedge rst_n_sync) begin
        checks = checks + 1;
        if ($realtime - last_posedge > 0.5) fail("rst_n_sync rose between clock edges");
    end
    always @(negedge rst_n) begin
        #0.9;
        checks = checks + 1;
        if (rst_n_sync !== 1'b0) fail("rst_n_sync did not fall at once");
    end

    integer i, seed = 777;
    real    t;

    initial begin
        $display("==============================================================");
        $display(" tb_reset_sync : reset synchronizer (Vu Quoc Anh, SE203519)");
        $display("==============================================================");

        // ---- Part 1: directed -------------------------------------------------------
        $display("Part 1: directed");
        #2;   checks = checks + 1; if (rst_n_sync !== 1'b0) fail("not 0 at power-up");
        #50;                                             // several edges in reset
        checks = checks + 1; if (rst_n_sync !== 1'b0) fail("rose while rst_n = 0");

        // release in the middle of a cycle (t = 52 ns, edges at 55 and 65)
        rst_n = 1'b1;
        @(posedge clk); #1;
        checks = checks + 1; if (rst_n_sync !== 1'b0) fail("rose after 1 edge");
        @(posedge clk); #1;
        checks = checks + 1; if (rst_n_sync !== 1'b1) fail("not 1 after 2 edges");

        // assert in the middle of a cycle: must fall without a clock edge
        #3 rst_n = 1'b0;
        #0.5; checks = checks + 1; if (rst_n_sync !== 1'b0) fail("assert waited for a clock");
        #20 rst_n = 1'b1;
        repeat (3) @(posedge clk);

        // short low glitch between two edges
        @(negedge clk); #1 rst_n = 1'b0; #1 rst_n = 1'b1;
        #0.1; checks = checks + 1; if (rst_n_sync !== 1'b0) fail("glitch did not reset");
        repeat (3) @(posedge clk); #1;
        checks = checks + 1; if (rst_n_sync !== 1'b1) fail("no release after glitch");
        $display("  Part 1 done: %0d checks, %0d errors", checks, errors);

        // ---- Part 2: random ------------------------------------------------------------
        $display("Part 2: 300 random assert / release times");
        for (i = 0; i < 300; i = i + 1) begin
            t = ($unsigned($random(seed)) % 4000) / 100.0;   // 0 .. 40 ns, 10 ps steps
            #(t) rst_n = 1'b0;
            t = ($unsigned($random(seed)) % 3000) / 100.0;
            #(t) rst_n = 1'b1;
        end
        #50;
        $display("  Part 2 done: %0d checks, %0d errors", checks, errors);

        if (errors == 0)
            $display("PASS: tb_reset_sync (Vu Quoc Anh, SE203519) %0d checks, 0 errors", checks);
        else
            $display("FAILED: tb_reset_sync (Vu Quoc Anh, SE203519) %0d checks, %0d errors", checks, errors);
        $finish;
    end

endmodule

`default_nettype wire
