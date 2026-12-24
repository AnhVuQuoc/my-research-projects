// =============================================================================
// File        : cpu_top.v   (REGRESSION WRAPPER, Phase 5)
// Module      : cpu_top
// Project     : Phase 5, RISC8 AXI4-Lite SoC. Regression of the Phase 3 tests.
// Author      : Vu Quoc Anh (SE203519)
// Job         : Gives the P5 cpu_core the old Phase 3 interface (program file,
//               256-byte data memory, 1-clock I/O page), so the 25 Phase 3
//               testbenches run unchanged on the modified core.
//               The data port of cpu_core is answered by a local memory system:
//                 default      : ddone = dreq (0 wait states, P3 timing exactly)
//                 +define+RAND_WAIT : every LD/ST waits 0 to 3 random clocks
//                                (bus freeze), to prove that the freeze logic
//                                keeps the pipeline exact.
//               io_cs is 1 in the single clock in which the access completes,
//               so a read with a side effect (FIFO pop) still happens once.
// =============================================================================
`default_nettype none

module cpu_top #(
    parameter PROGRAM_FILE     = "program.mem",
    parameter       IO_ENABLE  = 0,
    parameter [3:0] IO_PAGE    = 4'hF,
    parameter [7:0] IRQ_VECTOR = 8'h10
)(
    input  wire        clk,
    input  wire        rst,
    output wire [7:0]  pc_out,
    output wire [15:0] instr_out,
    output wire [7:0]  alu_out,
    output wire [7:0]  wb_data_out,
    output wire        zero_out,
    output wire        carry_out,
    output wire        halted,
    input  wire        irq,
    output wire        io_cs,
    output wire        io_we,
    output wire [3:0]  io_addr,
    output wire [7:0]  io_wdata,
    input  wire [7:0]  io_rdata
);

    wire [15:0] instr;
    wire        dreq, dwe, ddone;
    wire [7:0]  daddr, dwdata, drdata, mem_read_data;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        d_retire, d_freeze, d_stall, d_flush, d_sleep, d_cg_idle;
    /* verilator lint_on UNUSEDSIGNAL */

`ifdef NO_IF2
    localparam IF2 = 0;                     // P5 Rev 1 pipeline (ROM word straight to the IR)
`else
    localparam IF2 = 1;                     // P5 Rev 2: registered fetch stage
`endif

    cpu_core #(.IRQ_VECTOR(IRQ_VECTOR), .IF2(IF2)) CORE (
        .clk(clk), .rst(rst), .pc_out(pc_out), .instr_in(instr),
        .dreq(dreq), .dwe(dwe), .daddr(daddr), .dwdata(dwdata), .ddone(ddone), .drdata(drdata),
        .irq(irq), .halted(halted), .instr_out(instr_out), .wb_data_out(wb_data_out),
        .zero_out(zero_out), .carry_out(carry_out),
        .dbg_retire(d_retire), .dbg_freeze(d_freeze), .dbg_stall(d_stall), .dbg_flush(d_flush),
        .dbg_sleep(d_sleep), .cg_idle(d_cg_idle));

    instruction_memory #(.PROGRAM_FILE(PROGRAM_FILE)) IMEM (.address(pc_out), .instruction(instr));

    // ---------------- wait states ----------------
`ifdef RAND_WAIT
    integer wseed = 7;
    reg [1:0] next_w;                      // wait of the next request: 0..3 clocks
    reg [1:0] wleft;                       // clocks still to wait
    reg       wbusy;                       // a request is waiting
    initial begin next_w = 2'd1; wleft = 2'd0; wbusy = 1'b0; end
    assign ddone = dreq && (wbusy ? (wleft == 2'd0) : (next_w == 2'd0));
    always @(posedge clk) begin
        if (rst) begin wbusy <= 1'b0; wleft <= 2'd0; next_w <= 2'd1; end
        else if (dreq && !ddone && !wbusy) begin wbusy <= 1'b1; wleft <= next_w - 2'd1; end
        else if (wbusy && !ddone) wleft <= wleft - 2'd1;
        if (!rst && ddone) begin wbusy <= 1'b0; next_w <= $unsigned($random(wseed)) % 4; end
    end
`else
    assign ddone = dreq;
`endif

    // ---------------- data memory and I/O page ----------------
    wire io_hit = (IO_ENABLE != 0) && (daddr[7:4] == IO_PAGE);
    assign io_cs    = io_hit & dreq & ddone;
    assign io_we    = dwe;
    assign io_addr  = daddr[3:0];
    assign io_wdata = dwdata;

    data_memory DMEM (
        .clk        (clk),
        .address    (daddr),
        .write_data (dwdata),
        .mem_we     (dreq & dwe & ddone & ~io_hit),
        .read_data  (mem_read_data)
    );
    assign drdata  = io_hit ? io_rdata : mem_read_data;
    assign alu_out = CORE.ex_alu_result;

endmodule

`default_nettype wire
