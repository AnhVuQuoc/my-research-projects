// =============================================================================
// File        : tb_sar_sync.v
// Module      : tb_sar_sync
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Unit test of the P5 change in sar_adc_ctrl: CMP_SYNC = 1
//               (2 flip-flop synchronizer on adc_cmp, tick >= 3 clocks).
//               The comparator model answers 3 ns after the DAC code changes
//               (asynchronous to the clock). For DIV = 0, 1, 2, 7 and all 256
//               input levels (the middle of each code step), the result must
//               be exactly that code, and the conversion time must be
//               (SMP + 9) x (DIV_eff + 1) clocks with DIV_eff = max(DIV, 2).
// =============================================================================
`timescale 1ns / 1ps

module tb_sar_sync;
    reg        clk = 1'b0, rst_n = 1'b0;
    reg        en = 1'b0, trig = 1'b0;
    reg  [7:0] div = 8'd0, smp = 8'd3;
    reg  [8:0] level2;                              // input = level2 / 2 LSB
    reg        cmp = 1'b0;
    wire       adc_sample, busy, eoc, trig_miss;
    wire [1:0] adc_ch, result_ch;
    wire [7:0] adc_dac, result;
    always #5 clk = ~clk;

    sar_adc_ctrl #(.N(8), .CMP_SYNC(1)) dut (
        .clk (clk), .rst_n (rst_n), .en (en), .trig (trig), .cont (1'b0), .ch_sel (2'd0),
        .smp (smp), .div (div), .adc_cmp (cmp),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac),
        .busy (busy), .eoc (eoc), .result (result), .result_ch (result_ch), .trig_miss (trig_miss));

    always @(*) cmp <= #3 ({1'b0, adc_dac, 1'b0} <= {1'b0, level2});     // held input >= DAC

    integer errors = 0, d, code, t0, t, ndiv, divs [0:3];
    initial begin
        divs[0] = 0; divs[1] = 1; divs[2] = 2; divs[3] = 7;
        repeat (2) @(posedge clk);
        rst_n = 1'b1; en = 1'b1;
        for (d = 0; d < 4; d = d + 1) begin
            div = divs[d];
            ndiv = (divs[d] < 2) ? 2 : divs[d];
            for (code = 0; code < 256; code = code + 1) begin
                level2 = 2 * code + 1;                  // middle of the step
                @(negedge clk); trig = 1'b1; @(negedge clk); trig = 1'b0;
                t0 = $time - 5;                         // the clock edge that saw trig
                @(posedge eoc); t = ($time - t0) / 10;
                if (result !== code[7:0]) begin
                    if (errors < 10) $display("ERROR: DIV %0d input %0d: result %0d", div, code, result);
                    errors = errors + 1;
                end
                @(negedge busy);
            end
            $display("DIV = %0d (effective %0d): 256 codes, conversion %0d clocks (expected %0d)",
                     divs[d], ndiv, t, (smp + 9) * (ndiv + 1));
            if (t != (smp + 9) * (ndiv + 1)) errors = errors + 1;
        end
        if (errors == 0) $display("PASS: tb_sar_sync, SAR with comparator synchronizer (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end
endmodule
