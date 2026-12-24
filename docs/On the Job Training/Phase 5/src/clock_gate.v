// =============================================================================
// File        : clock_gate.v
// Module      : clock_gate
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Integrated clock gate (Rev 2): gclk = clk while en = 1, held
//               low while en = 0. The enable passes a latch that is open while
//               clk = 0, so en may change at any time in the cycle and gclk
//               never gets a short pulse (glitch free).
//   ASIC  (`define SKY130, set by config.json and the Yosys scripts): the
//         Sky130 ICG cell sky130_fd_sc_hd__dlclkp_1 (latch + AND in one
//         cell). STA checks its GATE pin as a clock gating check.
//   FPGA  (`define NO_CLOCK_GATE, set by fpga/build_pynq.tcl): gclk = clk.
//         A gate made of fabric logic would put a LUT in the clock path;
//         the enable is ignored, the design behaves the same, only the
//         power saving is lost.
//   other (simulation): a behavioral latch and an AND gate.
// Ports       :
//   clk      in   free running clock
//   en       in   1 = let the clock through
//   test_en  in   1 = force the clock on (scan test), tie to 0 if unused
//   gclk     out  gated clock
// =============================================================================
`default_nettype none

module clock_gate (
    input  wire clk,
    input  wire en,
    input  wire test_en,
    output wire gclk
);

`ifdef NO_CLOCK_GATE
    assign gclk = clk;
    /* verilator lint_off UNUSEDSIGNAL */
    wire unused = en | test_en;
    /* verilator lint_on UNUSEDSIGNAL */
`elsif SKY130
    sky130_fd_sc_hd__dlclkp_1 u_icg (
        .CLK  (clk),
        .GATE (en | test_en),
        .GCLK (gclk)
    );
`else
    reg en_lat;
    /* verilator lint_off LATCH */
    always @(*) begin
        if (!clk) en_lat = en | test_en;              // open while clk = 0
    end
    /* verilator lint_on LATCH */
    assign gclk = clk & en_lat;
`endif

endmodule

`default_nettype wire
