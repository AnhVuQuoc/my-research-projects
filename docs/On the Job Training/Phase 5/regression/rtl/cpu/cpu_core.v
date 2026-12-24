// =============================================================================
// File        : cpu_core.v
// Module      : cpu_core
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Origin      : cpu_top.v of Phase 4 (5-stage pipeline of Phase 3: forwarding,
//               hazard unit, precise interrupts, EI/DI/RETI/WFI, early decode).
// P5 changes  : 1. The data memory and the I/O page left the CPU. Every LD and
//                  ST now leaves through one generic data port
//                  (dreq, dwe, daddr, dwdata -> ddone, drdata) that knows
//                  nothing about AXI. axil_master turns it into AXI4-Lite.
//               2. Bus freeze: while a LD/ST in MEM waits for its bus
//                  handshake (dreq = 1, ddone = 0) the whole CPU behaves as if
//                  the clock had stopped: PC, IF/ID, the predecode register,
//                  ID/EX, EX/MEM, MEM/WB, the flags, the register-file write,
//                  HLT and the interrupt unit all hold (hold = freeze).
//               3. Debug outputs for performance counters: dbg_retire,
//                  dbg_freeze, dbg_stall, dbg_flush, dbg_sleep.
//                  Rev 2: cg_idle for the clock gate of the SoC.
//               4. `define NO_FORWARDING (Experiment 1) turns forwarding off in
//                  forwarding_unit and adds RAW stalls in hazard_unit.
// Rev 2       : 5. IF2 = 1 (default): a registered fetch stage. The ROM word
//                  is captured in fetch_register (IF1/IF2), and the predecode
//                  and the IR are fed from that register. The ROM read gets a
//                  whole clock: it was the worst setup path at the ss corner.
//                  Cost: a taken branch, an interrupt entry and RETI lose 2
//                  clocks instead of 1. IF2 = 0 gives the Rev 1 pipeline.
// Pipeline    :   IF1: PC -> instruction port (instr_in) -> IF1/IF2 (IF2 = 1)
//                 IF2: predecode -> IF/ID (IR + PDR)
//                 ID : decode, register read (bypassed), hazards, branch,
//                      HLT, interrupt decision -> ID/EX
//                 EX : forwarding MUXes -> ALU -> flags -> EX/MEM
//                 MEM: LD/ST over the data port (may wait: freeze) -> MEM/WB
//                 WB : register-file write
// Ports       :
//   clk, rst            in   clock; synchronous reset, active high
//   pc_out   [7:0]      out  fetch address (to the instruction ROM)
//   instr_in [15:0]     in   instruction word at pc_out (combinational ROM)
//   dreq                out  1 = MEM holds a LD or ST (held until ddone)
//   dwe                 out  1 = ST, 0 = LD
//   daddr    [7:0]      out  byte address (= register rs1)
//   dwdata   [7:0]      out  store data (= register rd)
//   ddone               in   1 = the bus transfer finishes this clock
//   drdata   [7:0]      in   load data, valid when ddone = 1
//   irq                 in   level interrupt request
//   halted              out  1 after HLT (until reset)
//   dbg_*               out  1-clock event flags for performance counters
// =============================================================================
`default_nettype none

module cpu_core #(
    parameter [7:0] IRQ_VECTOR = 8'h10,    // interrupt entry address
    parameter       IF2        = 1         // Rev 2: 1 = registered fetch stage
)(
    input  wire        clk,
    input  wire        rst,
    // ---- instruction port (local ROM, never waits) ----
    output wire [7:0]  pc_out,
    input  wire [15:0] instr_in,
    // ---- data port (to axil_master) ----
    output wire        dreq,
    output wire        dwe,
    output wire [7:0]  daddr,
    output wire [7:0]  dwdata,
    input  wire        ddone,
    input  wire [7:0]  drdata,
    // ---- interrupt and status ----
    input  wire        irq,
    output wire        halted,
    // ---- trace (testbench, waveforms) ----
    output wire [15:0] instr_out,           // instruction in EX (0000 = empty)
    output wire [7:0]  wb_data_out,         // register write data
    output wire        zero_out,
    output wire        carry_out,
    // ---- performance-counter events (1 clock each) ----
    output wire        dbg_retire,          // an instruction left WB
    output wire        dbg_freeze,          // clock lost to a bus wait
    output wire        dbg_stall,           // clock lost to a load-use / flag stall
    output wire        dbg_flush,           // clock lost to a taken branch / redirect
    output wire        dbg_sleep,           // CPU asleep in WFI
    output wire        cg_idle              // Rev 2: asleep (WFI) or halted, pipeline empty
);

    // ------------------------------------------------------------------------
    // Nets that cross stages
    // ------------------------------------------------------------------------
    wire        pc_sel, flush, stall, ir_load, id_ex_bubble;
    wire        pc_en, if_id_flush;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        load_use_stall, flag_stall, halt;        // trace only
    /* verilator lint_on UNUSEDSIGNAL */
    wire [7:0]  id_imm;
    wire        zero_flag, carry_flag;
    wire [7:0]  mem_alu_result;
    wire [2:0]  mem_rd;
    wire        mem_reg_we;
    wire [7:0]  wb_data;
    wire [2:0]  wb_rd;
    wire        wb_reg_we;

    // ---- P5: bus freeze ------------------------------------------------------
    // freeze = a LD/ST in MEM is waiting for the bus. Every state element of the
    // CPU holds (the same effect as stopping the clock), so no stage can move
    // into a stage that cannot be emptied.
    wire        freeze;

    // ========================================================================
    // STAGE 1: IF (fetch)
    // ========================================================================
    wire [7:0]  if_pc;
    wire [7:0]  if_pc_plus_1;
    wire [7:0]  if_pc_next;
    wire [7:0]  if_pc_branch;                             // after PC_MUX
    wire [7:0]  redirect_pc;
    wire        redirect, irq_take, irq_sleep, irq_restore, irq_sz, irq_sc;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        irq_reti, irq_ie;                         // trace only
    wire [7:0]  irq_epc;                                  // trace only
    /* verilator lint_on UNUSEDSIGNAL */
    wire        id_is_reti, id_is_ei, id_is_di, id_is_wfi;
    wire        flag_next_z, flag_next_c;
    wire [15:0] if_instr;

    assign if_pc_plus_1 = if_pc + 8'd1;                   // wraps 255 -> 0

    mux2 PC_MUX (
        .d0  (if_pc_plus_1),
        .d1  (id_imm),                                    // addr8, decided in ID
        .sel (pc_sel),
        .y   (if_pc_branch)
    );

    mux2 REDIR_MUX (                                      // NEW: interrupt entry or RETI
        .d0  (if_pc_branch),
        .d1  (redirect_pc),
        .sel (redirect),
        .y   (if_pc_next)
    );

    program_counter PC (
        .clk     (clk),
        .rst     (rst),
        .pc_en   (pc_en & ~freeze),                       // 0 on stall, halt or bus freeze
        .pc_next (if_pc_next),
        .pc_out  (if_pc)
    );

    assign if_instr = instr_in;                           // P5: ROM is outside the core

    // ---- Rev 2: IF1/IF2 register (fetch_register) ---------------------------
    //      Loads when the PC moves (pc_en), holds on stall, halt, WFI sleep and
    //      bus freeze, and empties on a wrong path (taken branch, interrupt
    //      entry, RETI). On halt and WFI it keeps its word: after a WFI wake
    //      up that word is the next instruction, and its address is the EPC.
    wire [15:0] f2_instr;
    wire [7:0]  f2_pc;
    wire        f2_valid;
    wire [7:0]  next_pc;                                  // next instruction to run

    generate
        if (IF2 != 0) begin : g_if2
            fetch_register FR (
                .clk             (clk),
                .rst             (rst),
                .load            (pc_en & ~freeze),
                .flush           ((flush | redirect) & ~freeze),
                .instruction_in  (if_instr),
                .pc_in           (if_pc),
                .instruction_out (f2_instr),
                .pc_out          (f2_pc),
                .valid_out       (f2_valid)
            );
        end
        else begin : g_if1                                // Rev 1: ROM word goes to the IR
            assign f2_instr = if_instr;
            assign f2_pc    = if_pc;
            assign f2_valid = 1'b1;
        end
    endgenerate

    assign next_pc = f2_valid ? f2_pc : if_pc;

    // IR and PDR take an empty slot when IF2 is empty (Rev 2)
    wire        ifid_flush = (if_id_flush | (ir_load & ~f2_valid)) & ~freeze;

    // ---- IF/ID pipeline register (the IR) ----------------------------------
    wire [15:0] id_instr;
    wire [7:0]  id_pc;
    wire        id_valid;

    instruction_register IR (
        .clk             (clk),
        .rst             (rst),
        .ir_load         (ir_load & ~freeze),
        .flush           (ifid_flush),                    // taken branch, halt, empty IF2
        .instruction_in  (f2_instr),
        .pc_in           (f2_pc),
        .instruction_out (id_instr),
        .pc_out          (id_pc),
        .valid_out       (id_valid)
    );

    // ---- P4 timing fix: decode the register-read fields one stage early ----
    //      PDEC is the same control_unit as CU, fed with the fetched word
    //      (Rev 2: the word in IF2, so the ROM is no longer in this path).
    //      Only its register-read outputs are used; synthesis removes the rest.
    wire [2:0]  if_ra, if_rb;
    wire        if_uses_a, if_uses_b, if_is_bz, if_is_bnz, if_is_reti, if_is_wfi, if_is_hlt;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [3:0]  pd_alu_ctrl;
    wire        pd_alu_src_sel, pd_wb_sel, pd_reg_we, pd_mem_we, pd_zero_we, pd_carry_we;
    wire        pd_is_jmp, pd_pc_sel, pd_flush, pd_is_ei, pd_is_di;
    /* verilator lint_on UNUSEDSIGNAL */

    control_unit PDEC (
        .opcode      (f2_instr[15:12]),
        .rd          (f2_instr[11:9]),
        .rs1         (f2_instr[8:6]),
        .rs2         (f2_instr[5:3]),
        .low3        (f2_instr[2:0]),
        .zero_flag   (1'b0),
        .stall       (1'b0),
        .alu_ctrl    (pd_alu_ctrl),
        .alu_src_sel (pd_alu_src_sel),
        .wb_sel      (pd_wb_sel),
        .reg_we      (pd_reg_we),
        .mem_we      (pd_mem_we),
        .zero_we     (pd_zero_we),
        .carry_we    (pd_carry_we),
        .uses_a      (if_uses_a),
        .uses_b      (if_uses_b),
        .ra          (if_ra),
        .rb          (if_rb),
        .is_jmp      (pd_is_jmp),
        .is_bz       (if_is_bz),
        .is_bnz      (if_is_bnz),
        .is_hlt      (if_is_hlt),
        .pc_sel      (pd_pc_sel),
        .flush       (pd_flush),
        .is_reti     (if_is_reti),
        .is_ei       (pd_is_ei),
        .is_di       (pd_is_di),
        .is_wfi      (if_is_wfi)
    );

    wire [2:0]  id_ra, id_rb;                             // registers really read
    wire        id_uses_a, id_uses_b, id_pd_is_bz, id_pd_is_bnz;
    wire        id_pd_is_reti, id_pd_is_wfi, id_pd_is_hlt;

    predecode_register PDR (
        .clk       (clk),
        .rst       (rst),
        .ir_load   (ir_load & ~freeze),
        .flush     (ifid_flush),
        .ra_in     (if_ra),
        .rb_in     (if_rb),
        .uses_a_in (if_uses_a),
        .uses_b_in (if_uses_b),
        .is_bz_in  (if_is_bz),
        .is_bnz_in (if_is_bnz),
        .is_reti_in(if_is_reti),
        .is_wfi_in (if_is_wfi),
        .is_hlt_in (if_is_hlt),
        .ra        (id_ra),
        .rb        (id_rb),
        .uses_a    (id_uses_a),
        .uses_b    (id_uses_b),
        .is_bz     (id_pd_is_bz),
        .is_bnz    (id_pd_is_bnz),
        .is_reti   (id_pd_is_reti),
        .is_wfi    (id_pd_is_wfi),
        .is_hlt    (id_pd_is_hlt)
    );

    // ========================================================================
    // STAGE 2: ID (decode, read-register select, register read, hazards,
    //              branch decision, halt)
    // ========================================================================
    wire [3:0]  id_opcode = id_instr[15:12];
    wire [2:0]  id_rd     = id_instr[11:9];
    wire [2:0]  id_rs1    = id_instr[8:6];
    wire [2:0]  id_rs2    = id_instr[5:3];
    assign      id_imm    = id_instr[7:0];                // overlaps rs1 and rs2

    wire [3:0]  id_alu_ctrl;
    wire        id_alu_src_sel, id_wb_sel, id_reg_we, id_mem_we, id_zero_we, id_carry_we;
    wire        id_is_bz, id_is_bnz, id_is_hlt;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        cu_uses_a, cu_uses_b;                     // P4: used by the check only
    wire [2:0]  cu_ra, cu_rb;
    /* verilator lint_on UNUSEDSIGNAL */
    /* verilator lint_off UNUSEDSIGNAL */
    wire        id_is_jmp;                                // trace only
    /* verilator lint_on UNUSEDSIGNAL */
    wire [7:0]  id_a_value, id_b_value;

    control_unit CU (
        .opcode      (id_opcode),
        .rd          (id_rd),
        .rs1         (id_rs1),
        .rs2         (id_rs2),
        .low3        (id_instr[2:0]),
        .zero_flag   (zero_flag),
        .stall       (stall),
        .alu_ctrl    (id_alu_ctrl),
        .alu_src_sel (id_alu_src_sel),
        .wb_sel      (id_wb_sel),
        .reg_we      (id_reg_we),
        .mem_we      (id_mem_we),
        .zero_we     (id_zero_we),
        .carry_we    (id_carry_we),
        .uses_a      (cu_uses_a),
        .uses_b      (cu_uses_b),
        .ra          (cu_ra),
        .rb          (cu_rb),
        .is_jmp      (id_is_jmp),
        .is_bz       (id_is_bz),
        .is_bnz      (id_is_bnz),
        .is_hlt      (id_is_hlt),
        .pc_sel      (pc_sel),
        .flush       (flush),
        .is_reti     (id_is_reti),
        .is_ei       (id_is_ei),
        .is_di       (id_is_di),
        .is_wfi      (id_is_wfi)
    );

    register_file RF (
        .clk (clk),
        .rst (rst),
        .ra  (id_ra),                                     // rs1, or rd for ADDI
        .rb  (id_rb),                                     // rs2, or rd for ST
        .wa  (wb_rd),
        .wd  (wb_data),
        .we  (wb_reg_we & ~freeze),                       // P5: no write while frozen
        .qa  (id_a_value),
        .qb  (id_b_value)
    );

    // ---- P4: simulation check, early decode == ID-stage decode -------------
`ifndef SYNTHESIS
    always @(posedge clk) begin
        if (!rst && ({id_ra, id_rb, id_uses_a, id_uses_b, id_pd_is_bz, id_pd_is_bnz,
                      id_pd_is_reti, id_pd_is_wfi, id_pd_is_hlt}
                 !== {cu_ra, cu_rb, cu_uses_a, cu_uses_b, id_is_bz, id_is_bnz,
                      id_is_reti, id_is_wfi, id_is_hlt}))
            $display("ERROR %m t=%0t: predecode %b differs from ID decode %b", $time,
                     {id_ra, id_rb, id_uses_a, id_uses_b, id_pd_is_bz, id_pd_is_bnz,
                      id_pd_is_reti, id_pd_is_wfi, id_pd_is_hlt},
                     {cu_ra, cu_rb, cu_uses_a, cu_uses_b, id_is_bz, id_is_bnz,
                      id_is_reti, id_is_wfi, id_is_hlt});
    end
`endif

    // ---- ID/EX outputs (declared here because HU needs some of them) -------
    wire [3:0]  ex_alu_ctrl;
    wire        ex_alu_src_sel, ex_wb_sel, ex_reg_we, ex_mem_we, ex_zero_we, ex_carry_we;
    wire [2:0]  ex_rd, ex_ra, ex_rb;
    wire [7:0]  ex_imm, ex_a_value, ex_b_value, ex_pc;
    wire        ex_valid;
    wire [15:0] ex_instr;

    hazard_unit HU (
        .id_ra          (id_ra),
        .id_rb          (id_rb),
        .id_uses_a      (id_uses_a),
        .id_uses_b      (id_uses_b),
        .id_is_bz       (id_pd_is_bz),                   // P4: from the predecode register
        .id_is_bnz      (id_pd_is_bnz),
        .ex_rd          (ex_rd),
        .ex_reg_we      (ex_reg_we),
        .ex_wb_sel      (ex_wb_sel),
        .ex_zero_we     (ex_zero_we),
        .mem_rd         (mem_rd),                         // P5: NO_FORWARDING only
        .mem_reg_we     (mem_reg_we),
        .load_use_stall (load_use_stall),
        .flag_stall     (flag_stall),
        .stall          (stall),
        .ir_load        (ir_load),
        .id_ex_bubble   (id_ex_bubble)
    );

    halt_unit HALT (
        .clk          (clk),
        .rst          (rst),
        .id_is_hlt    (id_pd_is_hlt & ~freeze),           // P4: predecoded; P5: not while frozen
        .stall        (stall),
        .branch_flush (flush),
        .halted       (halted),
        .halt         (halt),
        .pc_en        (pc_en),
        .if_id_flush  (if_id_flush),
        .take         (irq_take),
        .sleep        (irq_sleep),
        .redirect     (redirect)
    );

    irq_unit #(.VECTOR(IRQ_VECTOR)) IRQ (
        .clk         (clk),
        .rst         (rst),
        .hold        (freeze),                            // P5
        .irq         (irq),
        .id_valid    (id_valid),
        .id_pc       (id_pc),
        .if_pc       (next_pc),                           // Rev 2: IF2 word if any
        .stall       (stall),
        .branch      (pc_sel),
        .halted      (halted),
        .id_is_reti  (id_pd_is_reti),                     // P4: from the predecode register
        .id_is_ei    (id_is_ei),
        .id_is_di    (id_is_di),
        .id_is_wfi   (id_pd_is_wfi),
        .flag_next_z (flag_next_z),
        .flag_next_c (flag_next_c),
        .ie          (irq_ie),
        .epc         (irq_epc),
        .take        (irq_take),
        .reti_go     (irq_reti),
        .redirect    (redirect),
        .redirect_pc (redirect_pc),
        .sleep       (irq_sleep),
        .restore     (irq_restore),
        .sz          (irq_sz),
        .sc          (irq_sc)
    );

    // ---- ID/EX pipeline register -------------------------------------------
    id_ex_register ID_EX (
        .clk            (clk),
        .rst            (rst),
        .hold           (freeze),                         // P5
        .bubble         (id_ex_bubble | irq_take),        // NEW: squash the interrupted instruction
        .alu_ctrl_in    (id_alu_ctrl),
        .alu_src_sel_in (id_alu_src_sel),
        .wb_sel_in      (id_wb_sel),
        .reg_we_in      (id_reg_we),
        .mem_we_in      (id_mem_we),
        .zero_we_in     (id_zero_we),
        .carry_we_in    (id_carry_we),
        .rd_in          (id_rd),
        .ra_in          (id_ra),
        .rb_in          (id_rb),
        .imm_in         (id_imm),
        .a_value_in     (id_a_value),
        .b_value_in     (id_b_value),
        .pc_in          (id_pc),
        .valid_in       (id_valid),
        .instr_in       (id_instr),
        .alu_ctrl       (ex_alu_ctrl),
        .alu_src_sel    (ex_alu_src_sel),
        .wb_sel         (ex_wb_sel),
        .reg_we         (ex_reg_we),
        .mem_we         (ex_mem_we),
        .zero_we        (ex_zero_we),
        .carry_we       (ex_carry_we),
        .rd             (ex_rd),
        .ra             (ex_ra),
        .rb             (ex_rb),
        .imm            (ex_imm),
        .a_value        (ex_a_value),
        .b_value        (ex_b_value),
        .pc             (ex_pc),
        .valid          (ex_valid),
        .instr          (ex_instr)
    );

    // ========================================================================
    // STAGE 3: EX (forwarding, ALU, flags)
    // ========================================================================
    wire [1:0]  fwd_a_sel, fwd_b_sel;
    wire [7:0]  ex_op_a;                                  // forwarded port-A value
    wire [7:0]  ex_b_fwd;                                 // forwarded port-B value
    wire [7:0]  ex_op_b;                                  // ALU operand B
    wire [7:0]  ex_alu_result;
    wire        ex_alu_zero, ex_alu_carry;

    forwarding_unit FU (
        .ex_ra      (ex_ra),
        .ex_rb      (ex_rb),
        .mem_rd     (mem_rd),
        .mem_reg_we (mem_reg_we),
        .wb_rd      (wb_rd),
        .wb_reg_we  (wb_reg_we),
        .fwd_a_sel  (fwd_a_sel),
        .fwd_b_sel  (fwd_b_sel)
    );

    mux3 FWD_A_MUX (
        .d0  (ex_a_value),
        .d1  (wb_data),
        .d2  (mem_alu_result),
        .sel (fwd_a_sel),
        .y   (ex_op_a)
    );

    mux3 FWD_B_MUX (
        .d0  (ex_b_value),
        .d1  (wb_data),
        .d2  (mem_alu_result),
        .sel (fwd_b_sel),
        .y   (ex_b_fwd)
    );

    mux2 OPERAND_MUX (
        .d0  (ex_b_fwd),                                  // register operand
        .d1  (ex_imm),                                    // imm8 (LDI, ADDI)
        .sel (ex_alu_src_sel),
        .y   (ex_op_b)
    );

    alu ALU (
        .a        (ex_op_a),
        .b        (ex_op_b),
        .alu_ctrl (ex_alu_ctrl),
        .result   (ex_alu_result),
        .carry    (ex_alu_carry),
        .zero     (ex_alu_zero)
    );

    flag_register FLAGS (
        .clk        (clk),
        .rst        (rst),
        .zero_we    (ex_zero_we  & ~freeze),             // P5: hold while frozen
        .carry_we   (ex_carry_we & ~freeze),
        .zero_in    (ex_alu_zero),
        .carry_in   (ex_alu_carry),
        .zero_flag  (zero_flag),
        .carry_flag (carry_flag),
        .restore    (irq_restore & ~freeze),
        .restore_z  (irq_sz),
        .restore_c  (irq_sc)
    );
    assign flag_next_z = ex_zero_we  ? ex_alu_zero  : zero_flag;    // flags after this edge
    assign flag_next_c = ex_carry_we ? ex_alu_carry : carry_flag;

    // ---- EX/MEM pipeline register -------------------------------------------
    wire [7:0]  mem_store_data;
    wire        mem_mem_we, mem_wb_sel;
    wire [7:0]  mem_pc;
    wire        mem_valid;
    wire [15:0] mem_instr;

    ex_mem_register EX_MEM (
        .clk           (clk),
        .rst           (rst),
        .hold          (freeze),                          // P5
        .alu_result_in (ex_alu_result),                   // value, or LD/ST address
        .store_data_in (ex_b_fwd),                        // ST data = forwarded rd (port B)
        .rd_in         (ex_rd),
        .reg_we_in     (ex_reg_we),
        .mem_we_in     (ex_mem_we),
        .wb_sel_in     (ex_wb_sel),
        .pc_in         (ex_pc),
        .valid_in      (ex_valid),
        .instr_in      (ex_instr),
        .alu_result    (mem_alu_result),
        .store_data    (mem_store_data),
        .rd            (mem_rd),
        .reg_we        (mem_reg_we),
        .mem_we        (mem_mem_we),
        .wb_sel        (mem_wb_sel),
        .pc            (mem_pc),
        .valid         (mem_valid),
        .instr         (mem_instr)
    );

    // ========================================================================
    // STAGE 4: MEM (data memory)
    // ========================================================================
    // ---- P5: the data port. mem_mem_we and mem_wb_sel are 0 in a bubble, so
    //      only a real LD or ST asks for the bus. dreq stays 1 until ddone.
    wire        mem_is_ld = mem_wb_sel & mem_reg_we;      // only LD has both = 1
    assign dreq   = (mem_mem_we | mem_is_ld) & ~rst;
    assign dwe    = mem_mem_we;
    assign daddr  = mem_alu_result;                        // = register rs1
    assign dwdata = mem_store_data;                        // = register rd
    assign freeze = dreq & ~ddone;

    // ---- MEM/WB pipeline register --------------------------------------------
    wire [7:0]  wb_alu_result, wb_mem_data;
    wire        wb_wb_sel;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [7:0]  wb_pc;                                    // trace only
    wire        wb_valid;                                 // trace only: 1 = retires
    wire [15:0] wb_instr;                                 // trace only
    /* verilator lint_on UNUSEDSIGNAL */

    mem_wb_register MEM_WB (
        .clk           (clk),
        .rst           (rst),
        .hold          (freeze),                          // P5
        .alu_result_in (mem_alu_result),
        .mem_data_in   (drdata),                          // P5: valid when ddone = 1
        .rd_in         (mem_rd),
        .reg_we_in     (mem_reg_we),
        .wb_sel_in     (mem_wb_sel),
        .pc_in         (mem_pc),
        .valid_in      (mem_valid),
        .instr_in      (mem_instr),
        .alu_result    (wb_alu_result),
        .mem_data      (wb_mem_data),
        .rd            (wb_rd),
        .reg_we        (wb_reg_we),
        .wb_sel        (wb_wb_sel),
        .pc            (wb_pc),
        .valid         (wb_valid),
        .instr         (wb_instr)
    );

    // ========================================================================
    // STAGE 5: WB (write back)
    // ========================================================================
    mux2 WB_MUX (
        .d0  (wb_alu_result),
        .d1  (wb_mem_data),
        .sel (wb_wb_sel),
        .y   (wb_data)
    );

    // ========================================================================
    // Debug outputs
    // ========================================================================
    assign pc_out      = if_pc;
    assign instr_out   = ex_instr;
    assign wb_data_out = wb_data;
    assign zero_out    = zero_flag;
    assign carry_out   = carry_flag;

    // ---- P5: performance-counter events ------------------------------------
    assign dbg_retire = wb_valid & ~freeze;               // counted once per instruction
    assign dbg_freeze = freeze;
    assign dbg_stall  = stall & ~freeze;
    // Rev 2: with IF2 the clock after a flush is lost too (IF2 refills)
    reg flush_d;
    always @(posedge clk) begin
        if (rst)          flush_d <= 1'b0;
        else if (!freeze) flush_d <= pc_sel | redirect;
    end
    assign dbg_flush  = (pc_sel | redirect | ((IF2 != 0) & flush_d)) & ~freeze;
    assign dbg_sleep  = irq_sleep & ~freeze;

    // Rev 2: clock gating. Asleep in WFI (or halted) with every stage empty,
    // no clock edge changes any flip-flop of the core, so the SoC may stop its
    // clock (risc8_soc: clock_gate, enable = ~cg_idle | irq). WFI itself sits
    // in ID while it starts the sleep (id_valid = 1), so older instructions
    // always leave the pipeline before the clock stops.
    assign cg_idle    = (irq_sleep | halted) & ~id_valid & ~ex_valid & ~mem_valid & ~wb_valid;

endmodule

`default_nettype wire
