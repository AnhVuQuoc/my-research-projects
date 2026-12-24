// =============================================================================
// File        : axil_arbiter.v
// Module      : axil_arbiter
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : 2 AXI4-Lite masters -> 1 AXI4-Lite slave port (Rev 2).
//               Master 0 = CPU (axil_master), master 1 = DMA (dma8).
//               Write path and read path are arbitrated on their own, so a
//               CPU read and a DMA write can be in the fabric together.
//   One path:  IDLE: the round robin choice is connected at once (no lost
//              clock) and registered as the owner at the next edge
//              -> the owner stays connected
//              -> released after the response handshake (B or R).
//   Request :  write: AWVALID or WVALID (AXI lets W come first), read: ARVALID.
//   Choice  :  round robin. After a grant to master k, the other master has
//              priority, so neither can starve the other: a waiting master is
//              served after at most one transfer of the other one.
//   The choice of the first clock is stored as the owner at the same edge, so
//   the slave never sees VALID or an address change under it (AXI rule:
//   once VALID is high, it and the payload stay until READY): the master
//   connected in that clock is the owner from the next clock on.
//   A master that is not the owner sees READY = 0 and no response.
// Ports       : s0_* / s1_* slave ports (masters connect here), m_* master
//               port (to axil_interconnect), wr_owner / rd_owner (who holds
//               each path, for the error capture in apb_sysctl).
// =============================================================================
`default_nettype none

module axil_arbiter (
    input  wire        clk,
    input  wire        rst_n,
    // ---- master 0 (CPU) ----
    input  wire [31:0] s0_awaddr,
    input  wire [2:0]  s0_awprot,
    input  wire        s0_awvalid,
    output wire        s0_awready,
    input  wire [31:0] s0_wdata,
    input  wire [3:0]  s0_wstrb,
    input  wire        s0_wvalid,
    output wire        s0_wready,
    output wire [1:0]  s0_bresp,
    output wire        s0_bvalid,
    input  wire        s0_bready,
    input  wire [31:0] s0_araddr,
    input  wire [2:0]  s0_arprot,
    input  wire        s0_arvalid,
    output wire        s0_arready,
    output wire [31:0] s0_rdata,
    output wire [1:0]  s0_rresp,
    output wire        s0_rvalid,
    input  wire        s0_rready,
    // ---- master 1 (DMA) ----
    input  wire [31:0] s1_awaddr,
    input  wire [2:0]  s1_awprot,
    input  wire        s1_awvalid,
    output wire        s1_awready,
    input  wire [31:0] s1_wdata,
    input  wire [3:0]  s1_wstrb,
    input  wire        s1_wvalid,
    output wire        s1_wready,
    output wire [1:0]  s1_bresp,
    output wire        s1_bvalid,
    input  wire        s1_bready,
    input  wire [31:0] s1_araddr,
    input  wire [2:0]  s1_arprot,
    input  wire        s1_arvalid,
    output wire        s1_arready,
    output wire [31:0] s1_rdata,
    output wire [1:0]  s1_rresp,
    output wire        s1_rvalid,
    input  wire        s1_rready,
    // ---- to the interconnect ----
    output wire [31:0] m_awaddr,
    output wire [2:0]  m_awprot,
    output wire        m_awvalid,
    input  wire        m_awready,
    output wire [31:0] m_wdata,
    output wire [3:0]  m_wstrb,
    output wire        m_wvalid,
    input  wire        m_wready,
    input  wire [1:0]  m_bresp,
    input  wire        m_bvalid,
    output wire        m_bready,
    output wire [31:0] m_araddr,
    output wire [2:0]  m_arprot,
    output wire        m_arvalid,
    input  wire        m_arready,
    input  wire [31:0] m_rdata,
    input  wire [1:0]  m_rresp,
    input  wire        m_rvalid,
    output wire        m_rready,
    // ---- status ----
    output reg         wr_owner,                    // valid while wr_lock = 1 (from the
                                                    // clock after the request)
    output reg         rd_owner,
    output reg         wr_lock,
    output reg         rd_lock
);

    // =========================================================== write path
    wire wreq0 = s0_awvalid | s0_wvalid;
    wire wreq1 = s1_awvalid | s1_wvalid;
    reg  wr_prio;                                   // 1 = master 1 goes first
    wire wr_pick = wreq1 & (wr_prio | ~wreq0);      // 1 = grant master 1

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_lock <= 1'b0; wr_owner <= 1'b0; wr_prio <= 1'b0;
        end else if (!wr_lock) begin
            if (wreq0 | wreq1) begin
                wr_lock  <= 1'b1;
                wr_owner <= wr_pick;
                wr_prio  <= ~wr_pick;               // round robin
            end
        end else if (m_bvalid && m_bready) begin
            wr_lock <= 1'b0;
        end
    end

    wire wsel = wr_lock ? wr_owner : wr_pick;       // master connected now
    wire wact = wr_lock | wreq0 | wreq1;
    wire w0   = wact & ~wsel;
    wire w1   = wact &  wsel;

    assign m_awaddr   = wr_owner ? s1_awaddr : s0_awaddr;
    assign m_awprot   = wsel ? s1_awprot : s0_awprot;
    assign m_awvalid  = (w0 & s0_awvalid) | (w1 & s1_awvalid);
    assign m_wdata    = wsel ? s1_wdata  : s0_wdata;
    assign m_wstrb    = wsel ? s1_wstrb  : s0_wstrb;
    assign m_wvalid   = (w0 & s0_wvalid)  | (w1 & s1_wvalid);
    assign m_bready   = (w0 & s0_bready)  | (w1 & s1_bready);
    assign s0_awready = w0 & m_awready;
    assign s1_awready = w1 & m_awready;
    assign s0_wready  = w0 & m_wready;
    assign s1_wready  = w1 & m_wready;
    assign s0_bvalid  = w0 & m_bvalid;
    assign s1_bvalid  = w1 & m_bvalid;
    assign s0_bresp   = m_bresp;
    assign s1_bresp   = m_bresp;

    // =========================================================== read path
    reg  rd_prio;
    wire rd_pick = s1_arvalid & (rd_prio | ~s0_arvalid);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_lock <= 1'b0; rd_owner <= 1'b0; rd_prio <= 1'b0;
        end else if (!rd_lock) begin
            if (s0_arvalid | s1_arvalid) begin
                rd_lock  <= 1'b1;
                rd_owner <= rd_pick;
                rd_prio  <= ~rd_pick;
            end
        end else if (m_rvalid && m_rready) begin
            rd_lock <= 1'b0;
        end
    end

    wire rsel = rd_lock ? rd_owner : rd_pick;
    wire ract = rd_lock | s0_arvalid | s1_arvalid;
    wire r0   = ract & ~rsel;
    wire r1   = ract &  rsel;

    assign m_araddr   = rsel ? s1_araddr : s0_araddr;
    assign m_arprot   = rsel ? s1_arprot : s0_arprot;
    assign m_arvalid  = (r0 & s0_arvalid) | (r1 & s1_arvalid);
    assign m_rready   = (r0 & s0_rready)  | (r1 & s1_rready);
    assign s0_arready = r0 & m_arready;
    assign s1_arready = r1 & m_arready;
    assign s0_rvalid  = r0 & m_rvalid;
    assign s1_rvalid  = r1 & m_rvalid;
    assign s0_rdata   = m_rdata;
    assign s1_rdata   = m_rdata;
    assign s0_rresp   = m_rresp;
    assign s1_rresp   = m_rresp;

endmodule

`default_nettype wire
