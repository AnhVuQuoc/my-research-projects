// =============================================================================
// File        : dma8.v
// Module      : dma8
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Byte DMA (Rev 2): copies LEN bytes from SRC to DST over its own
//               AXI4-Lite master port (second master of axil_arbiter), one
//               byte read then one byte write per step, through the same
//               axil_master block as the CPU. Programmed over APB.
//   Registers (one 32-bit word each, offset from 0xC0 = paddr[3:2], data in
//   byte lane 0, the same rules as apb_gpio and apb_uart):
//     0xC0 SRC   R/W  source address (byte address of the 8-bit map)
//     0xC4 DST   R/W  destination address
//     0xC8 LEN   R/W  bytes left (counts down to 0 while the DMA runs)
//     0xCC CTRL  W    [0] START  [1] SRC_INC  [2] DST_INC  [3] IRQ_EN
//                     [4] CLEAR (DONE and ERR to 0)
//                R    [0] BUSY   [1] SRC_INC  [2] DST_INC  [3] IRQ_EN
//                     [4] DONE   [5] ERR
//     A write to SRC, DST, LEN or CTRL while BUSY = 1 is refused (PSLVERR),
//     except a CTRL write with START = 0 (it may change IRQ_EN or CLEAR).
//     START with LEN = 0 sets DONE at once (nothing to copy).
//   SRC_INC = 0 / DST_INC = 0 keep the address: a fixed port such as the
//   UART data register (0xF0) or the ADC FIFO (0x1A) can be a source or a
//   destination.
//   A transfer answered with SLVERR or DECERR stops the DMA: ERR = 1,
//   DONE = 1, SRC / DST / LEN show where it stopped.
//   irq = DONE & IRQ_EN (level, until CLEAR or a new START).
// Ports       : APB slave (registers), AXI4-Lite master (m_*), irq.
// =============================================================================
`default_nettype none

module dma8 (
    input  wire        clk,
    input  wire        rst_n,
    // ---- APB slave: registers ----
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] paddr,                       // only [3:2] is used
    input  wire [31:0] pwdata,                      // only [7:0] is used
    input  wire [3:0]  pstrb,                       // only [0] is used
    /* verilator lint_on UNUSEDSIGNAL */
    output reg  [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    // ---- AXI4-Lite master ----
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
    // ---- interrupt ----
    output wire        irq
);

    localparam S_IDLE = 2'd0, S_RD = 2'd1, S_WR = 2'd2;
    reg  [1:0] state;
    reg  [7:0] src, dst, len, data_q;
    reg        src_inc, dst_inc, irq_en, done, err;
    wire       busy = (state != S_IDLE);

    // ---------------- APB register access ----------------
    wire [1:0] r      = paddr[3:2];
    wire       wr_try = psel && penable && pwrite;
    wire       lane0  = pstrb[0];
    // refused: a write without byte lane 0, or a write while busy (CTRL without START is fine)
    wire       bad_wr = wr_try && (!lane0 || (busy && !((r == 2'd3) && !pwdata[0])));
    wire       wr_ok  = wr_try && !bad_wr;
    assign pready  = 1'b1;
    assign pslverr = bad_wr;

    always @(*) begin
        case (r)
            2'd0:    prdata = {24'h0, src};
            2'd1:    prdata = {24'h0, dst};
            2'd2:    prdata = {24'h0, len};
            default: prdata = {26'h0, err, done, irq_en, dst_inc, src_inc, busy};
        endcase
    end

    // ---------------- engine: read a byte, write it, count ----------------
    reg        req, we;
    wire       xfer_done;
    wire [7:0] rdata;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [1:0] last_resp;
    /* verilator lint_on UNUSEDSIGNAL */
    wire       resp_err = (m_bvalid && m_bready && (m_bresp != 2'b00)) ||
                          (m_rvalid && m_rready && (m_rresp != 2'b00));

    always @(*) begin
        req = (state == S_RD) || (state == S_WR);
        we  = (state == S_WR);
    end

    axil_master u_m (
        .clk (clk), .rst_n (rst_n),
        .req (req), .we (we), .addr (we ? dst : src), .wdata (data_q),
        .done (xfer_done), .rdata (rdata),
        .m_awaddr (m_awaddr), .m_awprot (m_awprot), .m_awvalid (m_awvalid), .m_awready (m_awready),
        .m_wdata (m_wdata), .m_wstrb (m_wstrb), .m_wvalid (m_wvalid), .m_wready (m_wready),
        .m_bresp (m_bresp), .m_bvalid (m_bvalid), .m_bready (m_bready),
        .m_araddr (m_araddr), .m_arprot (m_arprot), .m_arvalid (m_arvalid), .m_arready (m_arready),
        .m_rdata (m_rdata), .m_rresp (m_rresp), .m_rvalid (m_rvalid), .m_rready (m_rready),
        .last_resp (last_resp)
    );

    // error seen during the current transfer (axil_master may report done a
    // clock after the response with `define REG_DONE)
    reg err_seen;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            src <= 8'h00; dst <= 8'h00; len <= 8'h00; data_q <= 8'h00;
            src_inc <= 1'b0; dst_inc <= 1'b0; irq_en <= 1'b0;
            done <= 1'b0; err <= 1'b0; err_seen <= 1'b0;
        end else begin
            if (resp_err) err_seen <= 1'b1;
            case (state)
                S_IDLE: begin
                    if (wr_ok) begin
                        case (r)
                            2'd0: src <= pwdata[7:0];
                            2'd1: dst <= pwdata[7:0];
                            2'd2: len <= pwdata[7:0];
                            default: begin
                                src_inc <= pwdata[1];
                                dst_inc <= pwdata[2];
                                irq_en  <= pwdata[3];
                                if (pwdata[4]) begin done <= 1'b0; err <= 1'b0; end
                                if (pwdata[0]) begin
                                    done <= (len == 8'd0);
                                    err  <= 1'b0;
                                    err_seen <= 1'b0;
                                    if (len != 8'd0) state <= S_RD;
                                end
                            end
                        endcase
                    end
                end
                S_RD: if (xfer_done) begin
                    data_q <= rdata;
                    if (err_seen || resp_err) begin
                        err <= 1'b1; done <= 1'b1; state <= S_IDLE;
                    end else
                        state <= S_WR;
                end
                default: if (xfer_done) begin          // S_WR
                    if (err_seen || resp_err) begin
                        err <= 1'b1; done <= 1'b1; state <= S_IDLE;
                    end else begin
                        if (src_inc) src <= src + 8'd1;
                        if (dst_inc) dst <= dst + 8'd1;
                        len <= len - 8'd1;
                        if (len == 8'd1) begin done <= 1'b1; state <= S_IDLE; end
                        else                                state <= S_RD;
                    end
                end
            endcase
            // CTRL write while busy: IRQ_EN and CLEAR only
            if (busy && wr_ok && (r == 2'd3)) begin
                irq_en <= pwdata[3];
                if (pwdata[4]) begin done <= 1'b0; err <= 1'b0; end
            end
        end
    end

    assign irq = done & irq_en;

endmodule

`default_nettype wire
