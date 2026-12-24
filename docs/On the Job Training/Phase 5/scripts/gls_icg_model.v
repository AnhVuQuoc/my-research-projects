// =============================================================================
// gls_icg_model.v: simulation model of the Sky130 ICG cell for zero delay GLS
// Author : Vu Quoc Anh (SE203519), Rev 2
// The liberty file gives sky130_fd_sc_hd__dlclkp_1 no logic function, so the
// flat netlist written by Yosys keeps it as an empty cell. This model is the
// cell's behavior: a latch that is open while CLK is low, then an AND gate.
// GATE can change only while CLK is low and reach GCLK, so GCLK has no glitch.
// =============================================================================
module sky130_fd_sc_hd__dlclkp_1 (input CLK, input GATE, output GCLK);
    reg en_lat;
    always @(CLK or GATE)
        if (!CLK) en_lat = GATE;
    assign GCLK = CLK & en_lat;
endmodule
