// =============================================================================
// lec_icg_model.v: model of the Sky130 ICG cell for the equivalence check only
// Author : Vu Quoc Anh (SE203519), Rev 2
// The liberty file gives sky130_fd_sc_hd__dlclkp_1 no logic function (it is a
// latch + AND described as a clock gating cell), so Yosys has no SAT model for
// it. LEC puts this model in BOTH designs: GCLK = CLK & GATE. The cell is the
// same on both sides, so what LEC must prove is that its GATE input (the
// clock enable logic) and everything clocked by GCLK are equal.
// =============================================================================
module sky130_fd_sc_hd__dlclkp_1 (input CLK, input GATE, output GCLK);
    assign GCLK = CLK & GATE;
endmodule
