// =============================================================================
// File        : fv_arbiter.v
// Module      : fv_arbiter
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Formal harness of axil_arbiter (Rev 2), for Yosys + yosys-smtbmc
//               (scripts/run_formal.sh). Every input is free: the solver tries
//               all values in every clock, limited only by the assumptions.
//   Assumptions (the environment follows the rules the RTL relies on):
//     A1 masters keep VALID and the payload until READY (AXI rule)
//     A2 each master has at most one write and one read in flight (true for
//        axil_master and dma8): no new AW / W before the B of the last write,
//        no new AR before the last R
//     A3 the slave keeps BVALID / RVALID and the response until READY, and
//        answers only a transfer it has taken (B after AW and W, R after AR)
//   Properties (asserted in every reachable state):
//     P1 at most one master sees READY or a response on each channel
//     P2 the slave port follows A1 itself (no VALID drop, stable payload),
//        even while the masters change their requests
//     P3 a response goes only to the master that owns the transfer
//     P4 the slave port carries only the owner's channels
//     P5 fairness: while a master keeps asking, the other master gets at
//        most one new grant on that path (round robin)
// =============================================================================
`default_nettype none

module fv_arbiter (
    input wire        clk,
    input wire        rst_n,
    input wire [31:0] s0_awaddr, s0_wdata, s0_araddr, s1_awaddr, s1_wdata, s1_araddr,
    input wire [3:0]  s0_wstrb, s1_wstrb,
    input wire        s0_awvalid, s0_wvalid, s0_bready, s0_arvalid, s0_rready,
    input wire        s1_awvalid, s1_wvalid, s1_bready, s1_arvalid, s1_rready,
    input wire        m_awready, m_wready, m_bvalid, m_arready, m_rvalid,
    input wire [1:0]  m_bresp, m_rresp,
    input wire [31:0] m_rdata
);
    wire        s0_awready, s0_wready, s0_bvalid, s0_arready, s0_rvalid;
    wire        s1_awready, s1_wready, s1_bvalid, s1_arready, s1_rvalid;
    wire [1:0]  s0_bresp, s0_rresp, s1_bresp, s1_rresp;
    wire [31:0] s0_rdata, s1_rdata, m_awaddr, m_wdata, m_araddr;
    wire [3:0]  m_wstrb;
    wire [2:0]  m_awprot, m_arprot;
    wire        m_awvalid, m_wvalid, m_bready, m_arvalid, m_rready;
    wire        wr_owner, rd_owner, wr_lock, rd_lock;

    axil_arbiter dut (
        .clk (clk), .rst_n (rst_n),
        .s0_awaddr (s0_awaddr), .s0_awprot (3'b000), .s0_awvalid (s0_awvalid), .s0_awready (s0_awready),
        .s0_wdata (s0_wdata), .s0_wstrb (s0_wstrb), .s0_wvalid (s0_wvalid), .s0_wready (s0_wready),
        .s0_bresp (s0_bresp), .s0_bvalid (s0_bvalid), .s0_bready (s0_bready),
        .s0_araddr (s0_araddr), .s0_arprot (3'b000), .s0_arvalid (s0_arvalid), .s0_arready (s0_arready),
        .s0_rdata (s0_rdata), .s0_rresp (s0_rresp), .s0_rvalid (s0_rvalid), .s0_rready (s0_rready),
        .s1_awaddr (s1_awaddr), .s1_awprot (3'b000), .s1_awvalid (s1_awvalid), .s1_awready (s1_awready),
        .s1_wdata (s1_wdata), .s1_wstrb (s1_wstrb), .s1_wvalid (s1_wvalid), .s1_wready (s1_wready),
        .s1_bresp (s1_bresp), .s1_bvalid (s1_bvalid), .s1_bready (s1_bready),
        .s1_araddr (s1_araddr), .s1_arprot (3'b000), .s1_arvalid (s1_arvalid), .s1_arready (s1_arready),
        .s1_rdata (s1_rdata), .s1_rresp (s1_rresp), .s1_rvalid (s1_rvalid), .s1_rready (s1_rready),
        .m_awaddr (m_awaddr), .m_awprot (m_awprot), .m_awvalid (m_awvalid), .m_awready (m_awready),
        .m_wdata (m_wdata), .m_wstrb (m_wstrb), .m_wvalid (m_wvalid), .m_wready (m_wready),
        .m_bresp (m_bresp), .m_bvalid (m_bvalid), .m_bready (m_bready),
        .m_araddr (m_araddr), .m_arprot (m_arprot), .m_arvalid (m_arvalid), .m_arready (m_arready),
        .m_rdata (m_rdata), .m_rresp (m_rresp), .m_rvalid (m_rvalid), .m_rready (m_rready),
        .wr_owner (wr_owner), .rd_owner (rd_owner), .wr_lock (wr_lock), .rd_lock (rd_lock));

`ifdef FORMAL
    reg init = 1'b1;
    always @(posedge clk) init <= 1'b0;
    always @(*) if (init) assume (!rst_n);              // start in reset
    always @(*) if (!init) assume (rst_n);              // then run (async reset not re-entered)

    // ---------------- bookkeeping: transfers in flight ----------------
    reg aw0, w0, aw1, w1, ar0, ar1;                     // master k: AW / W / AR taken, response not yet
    reg saw, sw, sar;                                   // slave: AW / W / AR taken, response not yet
    always @(posedge clk) begin
        if (!rst_n) begin
            aw0 <= 0; w0 <= 0; aw1 <= 0; w1 <= 0; ar0 <= 0; ar1 <= 0; saw <= 0; sw <= 0; sar <= 0;
        end else begin
            if (s0_awvalid && s0_awready) aw0 <= 1;  if (s0_wvalid && s0_wready) w0 <= 1;
            if (s0_bvalid && s0_bready) begin aw0 <= 0; w0 <= 0; end
            if (s1_awvalid && s1_awready) aw1 <= 1;  if (s1_wvalid && s1_wready) w1 <= 1;
            if (s1_bvalid && s1_bready) begin aw1 <= 0; w1 <= 0; end
            if (s0_arvalid && s0_arready) ar0 <= 1;  if (s0_rvalid && s0_rready) ar0 <= 0;
            if (s1_arvalid && s1_arready) ar1 <= 1;  if (s1_rvalid && s1_rready) ar1 <= 0;
            if (m_awvalid && m_awready) saw <= 1;    if (m_wvalid && m_wready) sw <= 1;
            if (m_bvalid && m_bready) begin saw <= 0; sw <= 0; end
            if (m_arvalid && m_arready) sar <= 1;    if (m_rvalid && m_rready) sar <= 0;
        end
    end

    // ---------------- A1: masters keep VALID and payload until READY ----------------
    always @(posedge clk) if (!init && $past(rst_n)) begin
        if ($past(s0_awvalid && !s0_awready)) assume (s0_awvalid && s0_awaddr == $past(s0_awaddr));
        if ($past(s0_wvalid  && !s0_wready))  assume (s0_wvalid  && s0_wdata == $past(s0_wdata) && s0_wstrb == $past(s0_wstrb));
        if ($past(s0_arvalid && !s0_arready)) assume (s0_arvalid && s0_araddr == $past(s0_araddr));
        if ($past(s1_awvalid && !s1_awready)) assume (s1_awvalid && s1_awaddr == $past(s1_awaddr));
        if ($past(s1_wvalid  && !s1_wready))  assume (s1_wvalid  && s1_wdata == $past(s1_wdata) && s1_wstrb == $past(s1_wstrb));
        if ($past(s1_arvalid && !s1_arready)) assume (s1_arvalid && s1_araddr == $past(s1_araddr));
        // A3: the slave keeps its responses until READY
        if ($past(m_bvalid && !m_bready)) assume (m_bvalid && m_bresp == $past(m_bresp));
        if ($past(m_rvalid && !m_rready)) assume (m_rvalid && m_rresp == $past(m_rresp) && m_rdata == $past(m_rdata));
    end
    // A2: one transfer in flight per master and path
    always @(*) begin
        if (aw0) assume (!s0_awvalid);  if (w0) assume (!s0_wvalid);
        if (aw1) assume (!s1_awvalid);  if (w1) assume (!s1_wvalid);
        if (ar0) assume (!s0_arvalid);  if (ar1) assume (!s1_arvalid);
        // A3: the slave answers only what it has taken
        assume (!m_bvalid || (saw && sw));
        assume (!m_rvalid || sar);
        if (!rst_n) assume (!s0_awvalid && !s0_wvalid && !s0_arvalid && !s1_awvalid && !s1_wvalid && !s1_arvalid);
    end

    // ---------------- P1 and P3, P4 ----------------
    always @(*) if (rst_n && !init) begin
        assert (!(s0_awready && s1_awready));
        assert (!(s0_wready  && s1_wready));
        assert (!(s0_bvalid  && s1_bvalid));
        assert (!(s0_arready && s1_arready));
        assert (!(s0_rvalid  && s1_rvalid));
        if (s0_bvalid) assert (aw0 && w0);              // P3: B only to the owner of the write
        if (s1_bvalid) assert (aw1 && w1);
        if (s0_rvalid) assert (ar0);
        if (s1_rvalid) assert (ar1);
        if (m_bvalid)  assert (s0_bvalid || s1_bvalid); // P3: no response is lost
        if (m_rvalid)  assert (s0_rvalid || s1_rvalid);
        if (m_awvalid) assert (s0_awvalid || s1_awvalid);   // P4: nothing invented
        if (m_wvalid)  assert (s0_wvalid  || s1_wvalid);
        if (m_arvalid) assert (s0_arvalid || s1_arvalid);
        // the slave never holds more than one write and one read: the lock covers them
        if (saw || sw) assert (wr_lock);
        if (sar)       assert (rd_lock);
        // what a master has handed over is exactly what the slave holds, and the
        // path is locked to that master (also the induction invariants)
        assert (saw == (aw0 | aw1));
        assert (sw  == (w0  | w1));
        assert (sar == (ar0 | ar1));
        if (aw0 || w0) assert (wr_lock && !wr_owner);
        if (aw1 || w1) assert (wr_lock &&  wr_owner);
        if (ar0)       assert (rd_lock && !rd_owner);
        if (ar1)       assert (rd_lock &&  rd_owner);
    end

    // ---------------- P2: the slave port follows the AXI rules ----------------
    always @(posedge clk) if (!init && $past(rst_n) && rst_n) begin
        if ($past(m_awvalid && !m_awready)) assert (m_awvalid && m_awaddr == $past(m_awaddr));
        if ($past(m_wvalid  && !m_wready))  assert (m_wvalid  && m_wdata == $past(m_wdata) && m_wstrb == $past(m_wstrb));
        if ($past(m_arvalid && !m_arready)) assert (m_arvalid && m_araddr == $past(m_araddr));
    end

    // ---------------- P5: fairness (round robin) ----------------
    // A grant decision happens in a clock with the path free and a request;
    // the choice shows as wr_owner / rd_owner in the next clock (path locked).
    // wg_otherK counts the grants to the other master while master K keeps
    // asking. Checked by BMC (bounded); the induction run (SAFETY_ONLY) leaves
    // it out, because its invariant needs the internal priority bit.
`ifndef SAFETY_ONLY
    reg [1:0] wg_other0, wg_other1, rg_other0, rg_other1;
    reg       dw_p, dr_p, wq0_p, wq1_p, rq0_p, rq1_p;
    wire      wreq0 = s0_awvalid | s0_wvalid, wreq1 = s1_awvalid | s1_wvalid;
    wire      dec_w = !wr_lock && (wreq0 || wreq1);
    wire      dec_r = !rd_lock && (s0_arvalid || s1_arvalid);
    always @(posedge clk) begin
        if (!rst_n) begin
            wg_other0 <= 0; wg_other1 <= 0; rg_other0 <= 0; rg_other1 <= 0;
            dw_p <= 0; dr_p <= 0; wq0_p <= 0; wq1_p <= 0; rq0_p <= 0; rq1_p <= 0;
        end else begin
            dw_p <= dec_w; dr_p <= dec_r;
            wq0_p <= wreq0; wq1_p <= wreq1; rq0_p <= s0_arvalid; rq1_p <= s1_arvalid;
            if (!wreq0 || (dw_p && !wr_owner))                 wg_other0 <= 0;
            else if (dw_p && wr_owner && wq0_p && wg_other0 != 2'd3) wg_other0 <= wg_other0 + 1;
            if (!wreq1 || (dw_p && wr_owner))                  wg_other1 <= 0;
            else if (dw_p && !wr_owner && wq1_p && wg_other1 != 2'd3) wg_other1 <= wg_other1 + 1;
            if (!s0_arvalid || (dr_p && !rd_owner))            rg_other0 <= 0;
            else if (dr_p && rd_owner && rq0_p && rg_other0 != 2'd3) rg_other0 <= rg_other0 + 1;
            if (!s1_arvalid || (dr_p && rd_owner))             rg_other1 <= 0;
            else if (dr_p && !rd_owner && rq1_p && rg_other1 != 2'd3) rg_other1 <= rg_other1 + 1;
        end
    end
    always @(*) if (rst_n && !init) begin
        assert (wg_other0 <= 2'd1);
        assert (wg_other1 <= 2'd1);
        assert (rg_other0 <= 2'd1);
        assert (rg_other1 <= 2'd1);
    end
`endif
`endif
endmodule

`default_nettype wire
