// =============================================================================
// File        : apb_sysctl.v
// Module      : apb_sysctl
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : System control block (Rev 2), an APB slave with
//               1. an interrupt controller: 4 level sources, one enable bit
//                  each, CPU irq = OR of (source AND enable);
//               2. the bus error capture: the first SLVERR or DECERR answer on
//                  the fabric (from the CPU or from the DMA) is kept with its
//                  address, direction, master and cause (timeout or not) until
//                  software clears it; a second error before the clear only
//                  sets OVF;
//               3. the isolation status of the interconnect (slaves that missed
//                  the bus timeout and are cut off until reset).
//   Registers (one 32-bit word each, offset from 0xD0 = paddr[3:2], data in
//   byte lane 0):
//     0xD0 IRQ_STAT R    [3:0] sources: [0] Timer/ADC [1] UART [2] bus error
//                                        [3] DMA done
//                        [7:4] pending = sources AND enables
//     0xD4 IRQ_EN   R/W  [3:0] enables, reset value 0011 (Timer/ADC and UART:
//                        firmware written for rev 1 runs unchanged)
//                   R    [6:4] isolated slaves {APB, TADC, RAM}
//     0xD8 ERR_INFO R    [7] VALID [6] OVF [5] TIMEOUT [4] WRITE (0 = read)
//                        [3] MASTER (0 = CPU, 1 = DMA) [1:0] RESP
//                   W    [7] = 1 clears the record (write 1 to clear)
//     0xDC ERR_ADDR R    byte address of the captured transfer
//     Writes to IRQ_STAT or ERR_ADDR, and writes without byte lane 0, get
//     PSLVERR (the same rule as the other APB slaves).
//   The bus error source (bit 2) is ERR_INFO.VALID: it stays 1 until cleared.
// Ports       : APB slave; irq_src[3:0] in; err_* in (one clock event from
//               risc8_soc); iso[2:0] in; irq out
// =============================================================================
`default_nettype none

module apb_sysctl (
    input  wire        clk,
    input  wire        rst_n,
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
    // ---- interrupt sources (level) ----
    input  wire        src_tadc,
    input  wire        src_uart,
    input  wire        src_dma,
    // ---- bus error event (one clock) ----
    input  wire        err_evt,
    input  wire [7:0]  err_addr,
    input  wire        err_write,
    input  wire        err_master,
    input  wire        err_timeout,
    input  wire [1:0]  err_resp,
    input  wire        err_dual,                    // a second error in the same clock
    input  wire [2:0]  iso,                         // isolated slaves
    output wire        irq
);

    reg  [3:0] irq_en;
    reg        e_valid, e_ovf, e_to, e_wr, e_m;
    reg  [1:0] e_resp;
    reg  [7:0] e_addr;

    wire [3:0] src  = {src_dma, e_valid, src_uart, src_tadc};
    wire [3:0] pend = src & irq_en;
    assign irq = |pend;

    // ---------------- APB ----------------
    wire [1:0] r      = paddr[3:2];
    wire       wr_try = psel && penable && pwrite;
    wire       bad_wr = wr_try && (!pstrb[0] || (r == 2'd0) || (r == 2'd3));
    wire       wr_ok  = wr_try && !bad_wr;
    wire       clr    = wr_ok && (r == 2'd2) && pwdata[7];
    assign pready  = 1'b1;
    assign pslverr = bad_wr;

    always @(*) begin
        case (r)
            2'd0:    prdata = {24'h0, pend, src};
            2'd1:    prdata = {25'h0, iso, irq_en};
            2'd2:    prdata = {24'h0, e_valid, e_ovf, e_to, e_wr, e_m, 1'b0, e_resp};
            default: prdata = {24'h0, e_addr};
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            irq_en  <= 4'b0011;
            e_valid <= 1'b0; e_ovf <= 1'b0; e_to <= 1'b0; e_wr <= 1'b0; e_m <= 1'b0;
            e_resp  <= 2'b00; e_addr <= 8'h00;
        end else begin
            if (wr_ok && (r == 2'd1)) irq_en <= pwdata[3:0];
            // write 1 to clear; an error in the same clock as the clear is kept
            if (clr) begin                          // the whole record reads 0 after a clear
                e_valid <= 1'b0; e_ovf <= 1'b0; e_to <= 1'b0; e_wr <= 1'b0;
                e_m <= 1'b0; e_resp <= 2'b00; e_addr <= 8'h00;
            end
            if (err_evt) begin
                if (!e_valid || clr) begin
                    e_valid <= 1'b1; e_to <= err_timeout; e_wr <= err_write;
                    e_m <= err_master; e_resp <= err_resp; e_addr <= err_addr;
                end else
                    e_ovf <= 1'b1;
            end
            if (err_dual) e_ovf <= 1'b1;            // a read and a write error together
        end
    end

endmodule

`default_nettype wire
