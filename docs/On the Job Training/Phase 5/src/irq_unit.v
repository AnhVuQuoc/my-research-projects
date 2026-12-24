// =============================================================================
// File        : irq_unit.v
// Module      : irq_unit
// Project     : RISC-8 SoC: 8-bit pipelined CPU + 8-bit Timer / SAR ADC peripheral
// Author      : Vu Quoc Anh (SE203519)
// Stage       : ID (front-end control, like the branch decision)
// Job         : NEW. Interrupts for the 5-stage pipeline.
//   take_run   irq & IE & a valid instruction in ID (P4: also when it is
//              stalled or a taken branch, see the note at take_run):
//              EPC <- id_pc (that instruction is squashed and runs again after
//              RETI), PC <- VECTOR, IF/ID flushed, bubble into ID/EX, IE <- 0.
//   WFI        sleeps (front end frozen like HLT) until irq. With IE = 1 the
//              interrupt is taken with EPC = the word after WFI; with IE = 0 the
//              CPU only wakes up and continues.
//   RETI       PC <- EPC, IE <- 1, Z and C restored from the shadow copy.
//   EI, DI     set or clear IE. No nesting: IE is cleared on entry.
//   Flags      the shadow takes the value the flags have AFTER this edge, so a
//              flag write of the older instruction in EX is not lost.
// P4 change   : stall and branch removed from take_run, stall removed from
//               reti_go and wfi_now (timing: they put the interrupt logic on the
//               hazard -> stall -> PC / IR critical path). The branch input
//               stays in the port list for compatibility and is unused.
// =============================================================================
`default_nettype none

module irq_unit #(
    parameter [7:0] VECTOR = 8'h10
)(
    input  wire       clk,
    input  wire       rst,
    input  wire       hold,            // P5: 1 = keep all state (bus freeze)
    input  wire       irq,             // level, from the peripheral
    input  wire       id_valid,
    input  wire [7:0] id_pc,
    input  wire [7:0] if_pc,           // frozen at WFI + 1 while sleeping
    input  wire       stall,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire       branch,          // pc_sel: taken branch in ID (unused since P4)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire       halted,          // HLT: interrupts no longer accepted
    input  wire       id_is_reti,
    input  wire       id_is_ei,
    input  wire       id_is_di,
    input  wire       id_is_wfi,
    input  wire       flag_next_z,     // flags after this edge
    input  wire       flag_next_c,
    output reg        ie,
    output reg  [7:0] epc,
    output wire       take,            // interrupt accepted this clock
    output wire       reti_go,         // RETI executes this clock
    output wire       redirect,        // take | reti_go
    output wire [7:0] redirect_pc,
    output wire       sleep,           // hold the front end (WFI)
    output wire       restore,         // load the flags from the shadow
    output reg        sz,
    output reg        sc
);

    reg  sleeping;
    wire take_sleep = sleeping & irq & ie;
    // P4 timing fix: take_run no longer waits for ~stall and ~branch. The
    // instruction in ID is squashed either way (EPC = id_pc, re-executed after
    // RETI, a branch decides again with the restored flags), so the result is
    // the same precise interrupt, and stall / pc_sel leave the redirect path.
    // halt_unit lets redirect load the PC even when stall = 1.
    wire take_run   = ~sleeping & ~halted & irq & ie & id_valid & ~id_is_reti;
    // RETI and WFI read no register and no flag, so the hazard unit never
    // stalls them: ~stall is dropped from wfi_now and reti_go (P4 timing fix).
    wire wfi_now    = id_is_wfi & id_valid & ~take_run & ~irq;   // pending irq: WFI = NOP

    assign take        = take_run | take_sleep;
    assign reti_go     = id_is_reti & id_valid;
    assign redirect    = take | reti_go;
    assign redirect_pc = take ? VECTOR : epc;
    assign sleep       = wfi_now | (sleeping & ~irq);
    assign restore     = reti_go;

    always @(posedge clk) begin
        if (rst) begin
            ie <= 1'b0; epc <= 8'd0; sz <= 1'b0; sc <= 1'b0; sleeping <= 1'b0;
        end
        else if (!hold) begin
            if (take) begin
                ie <= 1'b0; epc <= take_sleep ? if_pc : id_pc; sz <= flag_next_z; sc <= flag_next_c;
            end
            else if (reti_go)                 ie <= 1'b1;
            else if (id_is_ei && id_valid && !stall) ie <= 1'b1;
            else if (id_is_di && id_valid && !stall) ie <= 1'b0;
            if (take || (sleeping && irq)) sleeping <= 1'b0;
            else if (wfi_now)              sleeping <= 1'b1;
        end
    end

endmodule

`default_nettype wire
