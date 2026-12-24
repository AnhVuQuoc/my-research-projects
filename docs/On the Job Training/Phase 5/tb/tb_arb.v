// =============================================================================
// File        : tb_arb.v
// Module      : tb_arb
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Stress test of axil_arbiter (Rev 2): two random AXI4-Lite masters
//               (axil_rand_master, 600 transfers each, all write orders, random
//               back-pressure) share one slave through the arbiter. The slave is
//               a 32-word memory model with random AWREADY / WREADY / ARREADY and
//               random response delays; it takes AW and W in any order.
//   Checks : every read byte (each master owns 16 words and models them),
//            AXI checkers on both master ports and on the slave port, and
//            fairness: while one master waits, the other one never gets two
//            grants in a row on the same path (round robin).
// =============================================================================
`timescale 1ns / 1ps

module tb_arb;
    reg clk = 1'b0, rst_n = 1'b0, start = 1'b0;
    always #5 clk = ~clk;

    // ---------------- two masters ----------------
    wire [31:0] a_awaddr, a_wdata, a_araddr, b_awaddr, b_wdata, b_araddr, a_rdata, b_rdata;
    wire [3:0]  a_wstrb, b_wstrb;
    wire [1:0]  a_bresp, a_rresp, b_bresp, b_rresp;
    wire        a_awvalid, a_awready, a_wvalid, a_wready, a_bvalid, a_bready, a_arvalid, a_arready, a_rvalid, a_rready;
    wire        b_awvalid, b_awready, b_wvalid, b_wready, b_bvalid, b_bready, b_arvalid, b_arready, b_rvalid, b_rready;
    wire        a_done, b_done;

    axil_rand_master #(.NAME("M0"), .SEED(11), .BASE(32'h00), .N(600), .GAP(0)) m0 (
        .clk (clk), .start (start), .done (a_done),
        .awaddr (a_awaddr), .awvalid (a_awvalid), .awready (a_awready),
        .wdata (a_wdata), .wstrb (a_wstrb), .wvalid (a_wvalid), .wready (a_wready),
        .bresp (a_bresp), .bvalid (a_bvalid), .bready (a_bready),
        .araddr (a_araddr), .arvalid (a_arvalid), .arready (a_arready),
        .rdata (a_rdata), .rresp (a_rresp), .rvalid (a_rvalid), .rready (a_rready));
    axil_rand_master #(.NAME("M1"), .SEED(29), .BASE(32'h40), .N(600), .GAP(0)) m1 (
        .clk (clk), .start (start), .done (b_done),
        .awaddr (b_awaddr), .awvalid (b_awvalid), .awready (b_awready),
        .wdata (b_wdata), .wstrb (b_wstrb), .wvalid (b_wvalid), .wready (b_wready),
        .bresp (b_bresp), .bvalid (b_bvalid), .bready (b_bready),
        .araddr (b_araddr), .arvalid (b_arvalid), .arready (b_arready),
        .rdata (b_rdata), .rresp (b_rresp), .rvalid (b_rvalid), .rready (b_rready));

    // ---------------- arbiter ----------------
    wire [31:0] s_awaddr, s_wdata, s_araddr;
    wire [2:0]  s_awprot, s_arprot;
    wire [3:0]  s_wstrb;
    reg  [31:0] s_rdata = 0;
    reg  [1:0]  s_bresp = 0, s_rresp = 0;
    wire        s_awvalid, s_wvalid, s_bready, s_arvalid, s_rready;
    reg         s_awready = 0, s_wready = 0, s_bvalid = 0, s_arready = 0, s_rvalid = 0;
    wire        wr_owner, rd_owner, wr_lock, rd_lock;

    axil_arbiter dut (
        .clk (clk), .rst_n (rst_n),
        .s0_awaddr (a_awaddr), .s0_awprot (3'b000), .s0_awvalid (a_awvalid), .s0_awready (a_awready),
        .s0_wdata (a_wdata), .s0_wstrb (a_wstrb), .s0_wvalid (a_wvalid), .s0_wready (a_wready),
        .s0_bresp (a_bresp), .s0_bvalid (a_bvalid), .s0_bready (a_bready),
        .s0_araddr (a_araddr), .s0_arprot (3'b000), .s0_arvalid (a_arvalid), .s0_arready (a_arready),
        .s0_rdata (a_rdata), .s0_rresp (a_rresp), .s0_rvalid (a_rvalid), .s0_rready (a_rready),
        .s1_awaddr (b_awaddr), .s1_awprot (3'b000), .s1_awvalid (b_awvalid), .s1_awready (b_awready),
        .s1_wdata (b_wdata), .s1_wstrb (b_wstrb), .s1_wvalid (b_wvalid), .s1_wready (b_wready),
        .s1_bresp (b_bresp), .s1_bvalid (b_bvalid), .s1_bready (b_bready),
        .s1_araddr (b_araddr), .s1_arprot (3'b000), .s1_arvalid (b_arvalid), .s1_arready (b_arready),
        .s1_rdata (b_rdata), .s1_rresp (b_rresp), .s1_rvalid (b_rvalid), .s1_rready (b_rready),
        .m_awaddr (s_awaddr), .m_awprot (s_awprot), .m_awvalid (s_awvalid), .m_awready (s_awready),
        .m_wdata (s_wdata), .m_wstrb (s_wstrb), .m_wvalid (s_wvalid), .m_wready (s_wready),
        .m_bresp (s_bresp), .m_bvalid (s_bvalid), .m_bready (s_bready),
        .m_araddr (s_araddr), .m_arprot (s_arprot), .m_arvalid (s_arvalid), .m_arready (s_arready),
        .m_rdata (s_rdata), .m_rresp (s_rresp), .m_rvalid (s_rvalid), .m_rready (s_rready),
        .wr_owner (wr_owner), .rd_owner (rd_owner), .wr_lock (wr_lock), .rd_lock (rd_lock));

    // ---------------- slave: 32-word memory, random timing ----------------
    integer sseed = 5;
    reg [7:0]  smem [0:127];
    reg        got_aw = 0, got_w = 0;
    reg [31:0] q_awaddr, q_wdata;
    reg [3:0]  q_wstrb;
    integer    k;
    initial for (k = 0; k < 128; k = k + 1) smem[k] = 8'h00;
    always @(posedge clk) begin
        // write: AW and W in any order, one at a time; B after both
        s_awready <= !got_aw && ({$random(sseed)} % 3 != 0);
        s_wready  <= !got_w  && ({$random(sseed)} % 3 != 0);
        if (s_awvalid && s_awready) begin got_aw <= 1'b1; q_awaddr <= s_awaddr; s_awready <= 1'b0; end
        if (s_wvalid  && s_wready)  begin got_w  <= 1'b1; q_wdata <= s_wdata; q_wstrb <= s_wstrb; s_wready <= 1'b0; end
        if (got_aw && got_w && !s_bvalid && ({$random(sseed)} % 2)) begin
            for (k = 0; k < 4; k = k + 1) if (q_wstrb[k]) smem[{q_awaddr[6:2], k[1:0]}] = q_wdata[8*k +: 8];
            s_bvalid <= 1'b1; s_bresp <= 2'b00;
        end
        if (s_bvalid && s_bready) begin s_bvalid <= 1'b0; got_aw <= 1'b0; got_w <= 1'b0; end
        // read: AR, then R after a random delay
        s_arready <= !s_rvalid && !s_arready && ({$random(sseed)} % 2);
        if (s_arvalid && s_arready) begin
            s_rvalid <= 1'b1; s_rresp <= 2'b00;
            s_rdata  <= {smem[{s_araddr[6:2], 2'd3}], smem[{s_araddr[6:2], 2'd2}],
                         smem[{s_araddr[6:2], 2'd1}], smem[{s_araddr[6:2], 2'd0}]};
            s_arready <= 1'b0;
        end
        if (s_rvalid && s_rready) s_rvalid <= 1'b0;
    end

    // ---------------- checkers ----------------
    axil_checker #(.NAME("ARB m0")) chk0 (
        .clk (clk), .rst_n (rst_n),
        .awaddr (a_awaddr), .awvalid (a_awvalid), .awready (a_awready), .wdata (a_wdata), .wstrb (a_wstrb),
        .wvalid (a_wvalid), .wready (a_wready), .bresp (a_bresp), .bvalid (a_bvalid), .bready (a_bready),
        .araddr (a_araddr), .arvalid (a_arvalid), .arready (a_arready), .rdata (a_rdata), .rresp (a_rresp),
        .rvalid (a_rvalid), .rready (a_rready));
    axil_checker #(.NAME("ARB m1")) chk1 (
        .clk (clk), .rst_n (rst_n),
        .awaddr (b_awaddr), .awvalid (b_awvalid), .awready (b_awready), .wdata (b_wdata), .wstrb (b_wstrb),
        .wvalid (b_wvalid), .wready (b_wready), .bresp (b_bresp), .bvalid (b_bvalid), .bready (b_bready),
        .araddr (b_araddr), .arvalid (b_arvalid), .arready (b_arready), .rdata (b_rdata), .rresp (b_rresp),
        .rvalid (b_rvalid), .rready (b_rready));
    axil_checker #(.NAME("ARB s")) chks (
        .clk (clk), .rst_n (rst_n),
        .awaddr (s_awaddr), .awvalid (s_awvalid), .awready (s_awready), .wdata (s_wdata), .wstrb (s_wstrb),
        .wvalid (s_wvalid), .wready (s_wready), .bresp (s_bresp), .bvalid (s_bvalid), .bready (s_bready),
        .araddr (s_araddr), .arvalid (s_arvalid), .arready (s_arready), .rdata (s_rdata), .rresp (s_rresp),
        .rvalid (s_rvalid), .rready (s_rready));

    // ---------------- fairness: no 2 grants in a row while the other waits ----------------
    integer fair_err = 0, n_wg = 0, n_rg = 0, n_contend = 0, n_rcontend = 0;
    reg     p_wlock = 0, p_rlock = 0, last_w = 0, last_r = 0, last_w_cont = 0, last_r_cont = 0;
    reg     have_w = 0, have_r = 0;                      // a previous grant exists
    wire    wreq0 = a_awvalid | a_wvalid, wreq1 = b_awvalid | b_wvalid;
    always @(posedge clk) if (rst_n) begin
        if (wr_lock && !p_wlock) begin                       // a new write grant
            n_wg = n_wg + 1;
            if (have_w && last_w_cont && (wr_owner == last_w)) begin
                fair_err = fair_err + 1; $display("ERROR: write grant %b twice while the other master waited", wr_owner);
            end
            last_w = wr_owner; have_w = 1;
        end
        if (!wr_lock) last_w_cont = wreq0 & wreq1;          // both asked at the decision
        if (wreq0 & wreq1 & !wr_lock) n_contend = n_contend + 1;
        if (a_arvalid & b_arvalid & !rd_lock) n_rcontend = n_rcontend + 1;
        if (rd_lock && !p_rlock) begin
            n_rg = n_rg + 1;
            if (have_r && last_r_cont && (rd_owner == last_r)) begin
                fair_err = fair_err + 1; $display("ERROR: read grant %b twice while the other master waited", rd_owner);
            end
            last_r = rd_owner; have_r = 1;
        end
        if (!rd_lock) last_r_cont = a_arvalid & b_arvalid;
        p_wlock = wr_lock; p_rlock = rd_lock;
    end

    integer errors;
    initial begin
        repeat (3) @(posedge clk); rst_n = 1'b1; repeat (2) @(posedge clk);
        start = 1'b1;
        wait (a_done && b_done);
        repeat (10) @(posedge clk);
        chk0.report; chk1.report; chks.report;
        $display("M0: %0d writes, %0d reads, max address wait %0d clocks | M1: %0d writes, %0d reads, max address wait %0d clocks",
                 m0.n_w, m0.n_r, m0.wait_max, m1.n_w, m1.n_r, m1.wait_max);
        $display("Grants: %0d write, %0d read; decisions with both masters asking: %0d write, %0d read; fairness errors %0d",
                 n_wg, n_rg, n_contend, n_rcontend, fair_err);
        errors = m0.errors + m1.errors + chk0.errors + chk1.errors + chks.errors + fair_err;
        if (errors == 0) $display("PASS: tb_arb, 2 random masters through axil_arbiter (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end
    initial begin #20000000; $display("ERROR: timeout"); $finish; end
endmodule
