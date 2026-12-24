// =============================================================================
// File        : axil_interconnect.v
// Module      : axil_interconnect
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519). Structure of the course interconnect
//               (P5 Lab Manual, Part G); the memory map and the number of
//               slaves are changed for this SoC (3 slaves instead of 4).
// Job         : AXI4-Lite, 1 master port -> 3 slaves + a default slave.
//   Address map (8-bit CPU address, zero-extended to 32 bits):
//     0x00 - 0x0F  slave 0 : data RAM                    (axil_ram)
//     0x10 - 0x1F  slave 1 : Phase 3 Timer + SAR ADC     (axil_tadc, 16 regs)
//     0xC0 - 0xFF  slave 2 : AXI4-Lite to APB bridge     (axil2apb -> DMA,
//                            SYSCTL, GPIO, UART)  (Rev 2: was 0xE0 - 0xFF)
//     anything else        : default slave, answers DECERR
//   Why 3: the Phase 3 timer and ADC are ONE block with ONE 16-register map
//   (P3 register file apb_regs8), so they need one slave, not two.
//   The write path and the read path are independent. Each one remembers which
//   slave took the address (wr_sel / rd_sel) from the address handshake (AW or
//   AR) until the response handshake (B or R), so the response always comes
//   from the right slave. Address and write data go to every slave; only the
//   VALID signals are steered.
//   Rev 2 (P5 review): W is routed only when its address is known (AW already
//   accepted, or AWVALID present now). AXI lets a master send W before AW;
//   rev 1 steered W with the decode of a STALE AWADDR in that case, so W could
//   go to the wrong slave, drop VALID at a slave port, or be swallowed by the
//   default slave. AXI allows a slave to wait for AWVALID before WREADY, so
//   holding WREADY = 0 until the address arrives is legal and needs no buffer.
//   Rev 2, bus timeout: a transfer that a slave has not finished TIMEOUT
//   clocks after its address was presented is ended by the interconnect with
//   SLVERR (s_bto / s_rto = 1 with the response), and that slave is isolated
//   (iso[x] = 1) until reset: later transfers to it get SLVERR at once from
//   the default slave. Isolation drops the VALID signals of the stuck slave
//   port, which AXI does not allow for a healthy slave: it is the last resort
//   for a slave that no longer answers (it needs a reset anyway). Without it
//   one dead peripheral would freeze the CPU forever (bus freeze). When one
//   path isolates a slave, a transfer of the other path with that slave is
//   cut off in the same clock (SLVERR), so an isolated slave never sees a
//   VALID again (proved in formal/fv_xbar.v).
// =============================================================================
`default_nettype none

module axil_interconnect #(
    parameter TIMEOUT = 32                          // Rev 2: clocks, 2..255
) (
    input  wire         clk,
    input  wire         rst_n,
    // ---------------- from the master ----------------
    input  wire [31:0]  s_awaddr,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [2:0]   s_awprot, input wire [2:0] s_arprot,     // no slave uses them
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire         s_awvalid, output reg s_awready,
    input  wire [31:0]  s_wdata,   input  wire [3:0] s_wstrb, input wire s_wvalid, output reg s_wready,
    output reg  [1:0]   s_bresp,   output reg  s_bvalid,      input wire s_bready,
    input  wire [31:0]  s_araddr,  input  wire s_arvalid,     output reg s_arready,
    output reg  [31:0]  s_rdata,   output reg [1:0] s_rresp,  output reg s_rvalid, input wire s_rready,
    // ---------------- shared by all slaves ----------------
    output wire [31:0]  m_awaddr,  output wire [31:0] m_wdata, output wire [3:0] m_wstrb,
    output wire [31:0]  m_araddr,
    // ---------------- per slave: x = 0 RAM, 1 TADC, 2 APB bridge ----------------
    output wire [2:0]   m_awvalid, input wire [2:0] m_awready,
    output wire [2:0]   m_wvalid,  input wire [2:0] m_wready,
    input  wire [2:0]   m_bvalid,  output wire [2:0] m_bready,
    input  wire [5:0]   m_bresp,                    // {bresp2, bresp1, bresp0}
    output wire [2:0]   m_arvalid, input wire [2:0] m_arready,
    input  wire [2:0]   m_rvalid,  output wire [2:0] m_rready,
    input  wire [5:0]   m_rresp,                    // {rresp2, rresp1, rresp0}
    input  wire [95:0]  m_rdata,                    // {rdata2, rdata1, rdata0}
    // ---------------- Rev 2: timeout status ----------------
    output reg          s_bto,                      // with BVALID: ended by the timeout
    output reg          s_rto,                      // with RVALID: ended by the timeout
    output reg  [2:0]   iso                         // isolated slaves
);

    localparam SEL_RAM = 2'd0, SEL_TADC = 2'd1, SEL_APB = 2'd2, SEL_ERR = 2'd3;
    localparam DECERR  = 2'b11, SLVERR = 2'b10;

    // ---------------- address decoder: the memory map in code ----------------
    /* verilator lint_off UNUSEDSIGNAL */
    function [1:0] decode(input [31:0] a);
        if      (a[31:4] == 28'h0000000)                        decode = SEL_RAM;
        else if (a[31:4] == 28'h0000001)                        decode = SEL_TADC;
        else if ((a[31:8] == 24'h000000) && (a[7:6] == 2'b11))  decode = SEL_APB;
        else                                                     decode = SEL_ERR;
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */

    // an isolated slave is answered by the default slave (SLVERR)
    function is_iso(input [1:0] sel, input [2:0] iso_v);
        is_iso = (sel != SEL_ERR) && iso_v[sel];
    endfunction

    assign m_awaddr = s_awaddr;
    assign m_wdata  = s_wdata;
    assign m_wstrb  = s_wstrb;
    assign m_araddr = s_araddr;

    // =========================================================== write path
    reg        wr_busy;                             // between AW handshake and B handshake
    reg  [1:0] wr_sel;
    wire [1:0] aw_raw = decode(s_awaddr);
    wire       aw_iso = is_iso(aw_raw, iso);
    wire [1:0] aw_dec = aw_iso ? SEL_ERR : aw_raw;
    wire [1:0] wsel   = wr_busy ? wr_sel : aw_dec;
    reg        err_aw_done, err_w_done, err_bvalid;   // default slave
    reg  [1:0] wr_eresp;                            // DECERR (no slave) or SLVERR (isolated, timeout)
    reg        w_done;                              // W taken by a real slave in this transfer
    reg  [7:0] wr_timer;

    wire       w_known = wr_busy || s_awvalid;      // rev 2: W has a known destination
    genvar x;
    generate for (x = 0; x < 3; x = x + 1) begin : g_wr
        assign m_awvalid[x] = s_awvalid && !wr_busy && (aw_dec == x);
        assign m_wvalid[x]  = s_wvalid  && w_known && !w_done && (wsel == x);
        assign m_bready[x]  = s_bready  && wr_busy && w_done && (wr_sel == x);
    end endgenerate

    always @(*) begin
        if (wr_busy)                 s_awready = 1'b0;
        else if (aw_dec == SEL_ERR)  s_awready = !err_aw_done;
        else                         s_awready = m_awready[aw_dec];
        if (!w_known)                s_wready  = 1'b0;     // rev 2: wait for the address
        else if (wsel == SEL_ERR)    s_wready  = !err_w_done;
        else                         s_wready  = !w_done && m_wready[wsel];
        if (wr_sel == SEL_ERR) begin
            s_bvalid = err_bvalid;
            s_bresp  = wr_eresp;
        end else begin
            s_bvalid = wr_busy && w_done && m_bvalid[wr_sel];  // Rev 2: no B before W (bad slave)
            s_bresp  = m_bresp[2*wr_sel +: 2];
        end
    end

    // Rev 2: timeout. The timer counts the clocks in which the SLAVE holds the
    // write back (VALID waiting for READY, or no B after W), not the clocks in
    // which the master is slow (W late, BREADY low).
    wire [1:0] wr_tgt  = wr_busy ? wr_sel : aw_dec;
    wire       aw_rdy  = (aw_dec == SEL_ERR) || m_awready[aw_dec];
    wire       w_rdy   = (wsel   == SEL_ERR) || m_wready[wsel];
    wire       b_vld   = (wr_sel == SEL_ERR) || m_bvalid[wr_sel];
    wire       aw_blk  = !wr_busy && s_awvalid && (aw_dec != SEL_ERR) && !aw_rdy;
    wire       w_blk   = s_wvalid && w_known && !w_done && (wsel != SEL_ERR) && !w_rdy;
    wire       b_blk   = wr_busy && (wr_sel != SEL_ERR) && w_done && !b_vld;
    wire       wr_wait = aw_blk || w_blk || b_blk;
    wire       wr_tout = wr_wait && (wr_timer == TIMEOUT[7:0] - 8'd1);
    // what this edge does with a real slave (used when the write is cut off)
    wire       aw_hs   = s_awvalid && s_awready;
    wire       w_hs    = s_wvalid && s_wready && (wsel != SEL_ERR);
    wire       b_hs    = s_bvalid && s_bready;
    // a write with a real slave: in flight, or its AW waiting (its W may be taken already)
    wire       wr_act  = wr_busy ? (wr_sel != SEL_ERR) : (s_awvalid && (aw_dec != SEL_ERR));
    wire       wr_on_x = wr_busy || aw_hs;          // with wr_act: AW is (or is now) with the slave

    // read side, declared here because each path also ends the other path's
    // transfer when that one isolates the same slave
    reg        rd_busy;                             // between AR handshake and R handshake
    reg  [1:0] rd_sel;
    wire [1:0] ar_raw = decode(s_araddr);
    wire       ar_iso = is_iso(ar_raw, iso);
    wire [1:0] ar_dec = ar_iso ? SEL_ERR : ar_raw;
    reg  [7:0] rd_timer;
    wire [1:0] rd_tgt  = rd_busy ? rd_sel : ar_dec;
    wire       ar_rdy  = (ar_dec == SEL_ERR) || m_arready[ar_dec];
    wire       r_vld   = (rd_sel == SEL_ERR) || m_rvalid[rd_sel];
    wire       ar_blk  = !rd_busy && s_arvalid && (ar_dec != SEL_ERR) && !ar_rdy;
    wire       r_blk   = rd_busy && (rd_sel != SEL_ERR) && !r_vld;
    wire       rd_wait = ar_blk || r_blk;
    wire       rd_tout = rd_wait && (rd_timer == TIMEOUT[7:0] - 8'd1);
    wire       ar_hs   = s_arvalid && s_arready;
    wire       r_hs    = s_rvalid && s_rready;
    wire       rd_act  = rd_busy ? (rd_sel != SEL_ERR) : (s_arvalid && (ar_dec != SEL_ERR));
    wire       rd_on_x = rd_busy || ar_hs;

    // cut off: own timeout, or the other path isolates the same slave now
    wire       wr_cut  = wr_tout || (rd_tout && wr_act && (wr_tgt == rd_tgt) && !b_hs);
    wire       rd_cut  = rd_tout || (wr_tout && rd_act && (rd_tgt == wr_tgt) && !r_hs);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_busy <= 1'b0; wr_sel <= SEL_RAM; w_done <= 1'b0; wr_timer <= 8'd0;
            err_aw_done <= 1'b0; err_w_done <= 1'b0; err_bvalid <= 1'b0;
            wr_eresp <= DECERR; s_bto <= 1'b0;
        end else begin
            wr_timer <= wr_wait ? wr_timer + 8'd1 : 8'd0;
            if (aw_hs) begin
                wr_busy <= 1'b1;
                wr_sel  <= aw_dec;
                if (aw_dec == SEL_ERR) wr_eresp <= aw_iso ? SLVERR : DECERR;
            end
            if (w_hs) w_done <= 1'b1;
            if (b_hs) begin
                wr_busy <= 1'b0; w_done <= 1'b0; s_bto <= 1'b0;
            end
            // default slave: take AW and W, then answer on B
            if (aw_hs && (aw_dec == SEL_ERR))                  err_aw_done <= 1'b1;
            if (s_wvalid && s_wready && (wsel == SEL_ERR))     err_w_done  <= 1'b1;
            if (err_aw_done && err_w_done && !err_bvalid)      err_bvalid  <= 1'b1;
            if (err_bvalid && s_bready) begin
                err_bvalid <= 1'b0; err_aw_done <= 1'b0; err_w_done <= 1'b0;
            end
            // Rev 2: cut off. The default slave finishes the transfer with SLVERR:
            // it takes the parts the stuck slave did not take (counting this
            // edge's handshakes), then answers B.
            if (wr_cut) begin
                s_bto        <= 1'b1;
                wr_eresp     <= SLVERR;
                wr_timer     <= 8'd0;
                if (wr_on_x) begin                  // AW is (or is now) with the slave
                    wr_sel      <= SEL_ERR;
                    err_aw_done <= 1'b1;
                end else
                    err_aw_done <= 1'b0;            // AW still waits: isolation sends it
                err_w_done   <= w_done || w_hs;     // to the default slave
            end
        end
    end

    // =========================================================== read path
    reg        err_rvalid;
    reg  [1:0] rd_eresp;

    generate for (x = 0; x < 3; x = x + 1) begin : g_rd
        assign m_arvalid[x] = s_arvalid && !rd_busy && (ar_dec == x);
        assign m_rready[x]  = s_rready  && rd_busy  && (rd_sel == x);
    end endgenerate

    always @(*) begin
        if (rd_busy)                 s_arready = 1'b0;
        else if (ar_dec == SEL_ERR)  s_arready = 1'b1;
        else                         s_arready = m_arready[ar_dec];
        if (rd_sel == SEL_ERR) begin
            s_rvalid = err_rvalid;
            s_rresp  = rd_eresp;
            s_rdata  = 32'h0;
        end else begin
            s_rvalid = rd_busy && m_rvalid[rd_sel];
            s_rresp  = m_rresp[2*rd_sel +: 2];
            s_rdata  = m_rdata[32*rd_sel +: 32];
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_busy <= 1'b0; rd_sel <= SEL_RAM; err_rvalid <= 1'b0; rd_timer <= 8'd0;
            rd_eresp <= DECERR; s_rto <= 1'b0;
        end else begin
            rd_timer <= rd_wait ? rd_timer + 8'd1 : 8'd0;
            if (ar_hs) begin
                rd_busy <= 1'b1;
                rd_sel  <= ar_dec;
                if (ar_dec == SEL_ERR) begin
                    err_rvalid <= 1'b1;
                    rd_eresp   <= ar_iso ? SLVERR : DECERR;
                end
            end
            if (r_hs) begin
                rd_busy    <= 1'b0;
                err_rvalid <= 1'b0;
                s_rto      <= 1'b0;
            end
            // Rev 2: cut off. If the address is (or is now) with the slave, answer
            // SLVERR now; if not, isolation sends it to the default slave.
            if (rd_cut) begin
                s_rto       <= 1'b1;
                rd_timer    <= 8'd0;
                if (rd_on_x) begin
                    rd_busy    <= 1'b1;
                    rd_sel     <= SEL_ERR;
                    err_rvalid <= 1'b1;
                    rd_eresp   <= SLVERR;
                end
            end
        end
    end

    // =========================================================== isolation
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) iso <= 3'b000;
        else        iso <= iso | ({2'b00, wr_tout} << wr_tgt) | ({2'b00, rd_tout} << rd_tgt);
    end

endmodule

`default_nettype wire
