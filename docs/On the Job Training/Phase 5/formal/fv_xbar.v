// =============================================================================
// File        : fv_xbar.v
// Module      : fv_xbar
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Formal harness of axil_interconnect (Rev 2) with TIMEOUT = 4:
//               the master port never hangs and stays legal, whatever the
//               three slaves do (they may never answer at all).
//   Assumptions:
//     M1 the master follows AXI (VALID and payload held until READY), has at
//        most one write and one read in flight, raises W together with AW
//        (or before), and is always ready for B and R (as axil_master)
//     S1 a slave keeps a raised BVALID / RVALID (and the response) until the
//        handshake; otherwise it is free: READY may come and go, and it may
//        wait forever on any channel
//   Properties:
//     L1 every write gets its B at most WBOUND clocks after AWVALID rose
//     L2 every read gets its R at most RBOUND clocks after ARVALID rose
//     S2 the master never sees a B without a write in flight (AW and W
//        taken), nor an R without a read in flight
//     S3 an isolated slave sees no VALID any more, and isolation only grows
// =============================================================================
`default_nettype none

module fv_xbar (
    input wire        clk,
    input wire        rst_n,
    input wire [31:0] s_awaddr, s_wdata, s_araddr,
    input wire [3:0]  s_wstrb,
    input wire        s_awvalid, s_wvalid, s_arvalid,
    input wire [2:0]  m_awready, m_wready, m_bvalid, m_arready, m_rvalid,
    input wire [5:0]  m_bresp, m_rresp,
    input wire [95:0] m_rdata
);
    localparam T = 4;
    localparam WBOUND = 3 * T + 6, RBOUND = 2 * T + 4;
    wire        s_awready, s_wready, s_bvalid, s_arready, s_rvalid, s_bto, s_rto;
    wire [1:0]  s_bresp, s_rresp;
    wire [31:0] s_rdata, m_awaddr, m_wdata, m_araddr;
    wire [3:0]  m_wstrb;
    wire [2:0]  m_awvalid, m_wvalid, m_bready, m_arvalid, m_rready, iso;
    wire        s_bready = 1'b1, s_rready = 1'b1;   // M1: always ready for responses

    axil_interconnect #(.TIMEOUT(T)) dut (
        .clk (clk), .rst_n (rst_n),
        .s_awaddr (s_awaddr), .s_awprot (3'b000), .s_arprot (3'b000),
        .s_awvalid (s_awvalid), .s_awready (s_awready),
        .s_wdata (s_wdata), .s_wstrb (s_wstrb), .s_wvalid (s_wvalid), .s_wready (s_wready),
        .s_bresp (s_bresp), .s_bvalid (s_bvalid), .s_bready (s_bready),
        .s_araddr (s_araddr), .s_arvalid (s_arvalid), .s_arready (s_arready),
        .s_rdata (s_rdata), .s_rresp (s_rresp), .s_rvalid (s_rvalid), .s_rready (s_rready),
        .m_awaddr (m_awaddr), .m_wdata (m_wdata), .m_wstrb (m_wstrb), .m_araddr (m_araddr),
        .m_awvalid (m_awvalid), .m_awready (m_awready), .m_wvalid (m_wvalid), .m_wready (m_wready),
        .m_bvalid (m_bvalid), .m_bready (m_bready), .m_bresp (m_bresp),
        .m_arvalid (m_arvalid), .m_arready (m_arready), .m_rvalid (m_rvalid), .m_rready (m_rready),
        .m_rresp (m_rresp), .m_rdata (m_rdata),
        .s_bto (s_bto), .s_rto (s_rto), .iso (iso));

`ifdef FORMAL
    reg init = 1'b1;
    always @(posedge clk) init <= 1'b0;
    always @(*) if (init) assume (!rst_n);
    always @(*) if (!init) assume (rst_n);

    // ---------------- master bookkeeping ----------------
    reg aw_t, w_t, ar_t;                            // taken, response not yet
    reg [5:0] wcnt, rcnt;                           // clocks since the request rose
    always @(posedge clk) begin
        if (!rst_n) begin
            aw_t <= 0; w_t <= 0; ar_t <= 0; wcnt <= 0; rcnt <= 0;
        end else begin
            if (s_awvalid && s_awready) aw_t <= 1;
            if (s_wvalid && s_wready)   w_t  <= 1;
            if (s_bvalid && s_bready) begin aw_t <= 0; w_t <= 0; end
            if (s_arvalid && s_arready) ar_t <= 1;
            if (s_rvalid && s_rready)   ar_t <= 0;
            if (s_bvalid && s_bready)              wcnt <= 0;
            else if ((s_awvalid || aw_t) && wcnt != 6'd63) wcnt <= wcnt + 1;
            if (s_rvalid && s_rready)              rcnt <= 0;
            else if ((s_arvalid || ar_t) && rcnt != 6'd63) rcnt <= rcnt + 1;
        end
    end

    // ---------------- M1 ----------------
    always @(posedge clk) if (!init && $past(rst_n)) begin
        if ($past(s_awvalid && !s_awready)) assume (s_awvalid && s_awaddr == $past(s_awaddr));
        if ($past(s_wvalid && !s_wready))   assume (s_wvalid && s_wdata == $past(s_wdata) && s_wstrb == $past(s_wstrb));
        if ($past(s_arvalid && !s_arready)) assume (s_arvalid && s_araddr == $past(s_araddr));
    end
    always @(*) begin
        if (aw_t) assume (!s_awvalid);
        if (w_t)  assume (!s_wvalid);
        if (ar_t) assume (!s_arvalid);
        if (s_awvalid && !w_t) assume (s_wvalid);   // W with (or before) AW
        if (s_wvalid && !aw_t) assume (s_awvalid);  // and AW with W: one write at a time
        if (!rst_n) assume (!s_awvalid && !s_wvalid && !s_arvalid);
    end

    // ---------------- S1: slaves keep a raised signal until the handshake ----------------
    genvar x;
    generate for (x = 0; x < 3; x = x + 1) begin : g_s
        always @(posedge clk) if (!init && $past(rst_n)) begin
            if ($past(m_bvalid[x]  && !m_bready[x]))  assume (m_bvalid[x] && m_bresp[2*x +: 2] == $past(m_bresp[2*x +: 2]));
            if ($past(m_rvalid[x]  && !m_rready[x]))  assume (m_rvalid[x] && m_rresp[2*x +: 2] == $past(m_rresp[2*x +: 2])
                                                              && m_rdata[32*x +: 32] == $past(m_rdata[32*x +: 32]));
        end
        // S3: an isolated slave sees no VALID
        always @(*) if (rst_n && !init && iso[x]) assert (!m_awvalid[x] && !m_wvalid[x] && !m_arvalid[x]);
    end endgenerate

    // ---------------- properties ----------------
    always @(*) if (rst_n && !init) begin
        assert (wcnt <= WBOUND);                    // L1
        assert (rcnt <= RBOUND);                    // L2
        if (s_bvalid) assert (aw_t && w_t);         // S2
        if (s_rvalid) assert (ar_t);
    end
    always @(posedge clk) if (!init && $past(rst_n) && rst_n)
        assert ((iso & $past(iso)) == $past(iso));  // S3: isolation never goes away
`endif
endmodule

`default_nettype wire
