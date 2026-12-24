// =============================================================================
// File        : axil2apb.v
// Module      : axil2apb
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519). Reused from the P5 Lab Manual, Part F
//               (course reference). Rev 2: 4 APB slaves (DMA and SYSCTL
//               added), the window grows to 0xC0..0xFF.
// Job         : AXI4-Lite slave -> APB master (bridge) + APB address decoder.
//   APB moves one transfer at a time in two phases:
//     SETUP  : PSEL = 1, PENABLE = 0  (address, direction, data are set up)
//     ACCESS : PSEL = 1, PENABLE = 1  (the slave answers; PREADY = 0 = wait)
//   Bridge FSM: IDLE -> SETUP -> ACCESS (-> ACCESS while !PREADY) -> RESP
//     write: take AW + W together, then answer on B
//     read : take AR, then answer on R with PRDATA
//   APB map (window 0xC0..0xFF): 0xC0-0xCF DMA (psel_dma), 0xD0-0xDF SYSCTL
//   (psel_sys), 0xE0-0xEF GPIO (psel_gpio), 0xF0-0xFF UART (psel_uart)
//   PSLVERR from a slave becomes SLVERR (2'b10) on B or R.
// =============================================================================
`default_nettype none

module axil2apb (
    input  wire        clk,
    input  wire        rst_n,
    // AXI4-Lite slave side
    input  wire [31:0] s_awaddr,  input  wire s_awvalid, output wire s_awready,
    input  wire [31:0] s_wdata,   input  wire [3:0] s_wstrb, input wire s_wvalid, output wire s_wready,
    output reg  [1:0]  s_bresp,   output reg  s_bvalid,  input  wire s_bready,
    input  wire [31:0] s_araddr,  input  wire s_arvalid, output wire s_arready,
    output reg  [31:0] s_rdata,   output reg [1:0] s_rresp, output reg s_rvalid, input wire s_rready,
    // APB master side (shared by all APB slaves)
    output reg  [31:0] paddr,
    output reg         pwrite,
    output reg  [31:0] pwdata,
    output reg  [3:0]  pstrb,
    output reg         penable,
    output wire        psel_uart,
    output wire        psel_gpio,
    output wire        psel_sys,                    // Rev 2
    output wire        psel_dma,                    // Rev 2
    input  wire [31:0] prdata_uart, input wire pready_uart, input wire pslverr_uart,
    input  wire [31:0] prdata_gpio, input wire pready_gpio, input wire pslverr_gpio,
    input  wire [31:0] prdata_sys,  input wire pready_sys,  input wire pslverr_sys,
    input  wire [31:0] prdata_dma,  input wire pready_dma,  input wire pslverr_dma
);

    localparam S_IDLE = 2'd0, S_SETUP = 2'd1, S_ACCESS = 2'd2, S_RESP = 2'd3;
    reg [1:0] state;
    reg       psel;

    // ---------------- APB decoder ----------------
    wire hit_uart = (paddr[7:4] == 4'hF);
    wire hit_gpio = (paddr[7:4] == 4'hE);
    wire hit_sys  = (paddr[7:4] == 4'hD);
    wire hit_dma  = (paddr[7:4] == 4'hC);
    assign psel_uart = psel && hit_uart;
    assign psel_gpio = psel && hit_gpio;
    assign psel_sys  = psel && hit_sys;
    assign psel_dma  = psel && hit_dma;
    wire        pready  = hit_uart ? pready_uart  : hit_gpio ? pready_gpio  :
                          hit_sys  ? pready_sys   : hit_dma  ? pready_dma   : 1'b1;
    wire        pslverr = hit_uart ? pslverr_uart : hit_gpio ? pslverr_gpio :
                          hit_sys  ? pslverr_sys  : hit_dma  ? pslverr_dma  : 1'b1;
    wire [31:0] prdata  = hit_uart ? prdata_uart  : hit_gpio ? prdata_gpio  :
                          hit_sys  ? prdata_sys   : hit_dma  ? prdata_dma   : 32'h0;

    // ---------------- AXI side handshakes (only in IDLE) ----------------
    wire take_wr = (state == S_IDLE) && s_awvalid && s_wvalid;      // writes first
    wire take_rd = (state == S_IDLE) && !take_wr && s_arvalid;
    assign s_awready = take_wr;
    assign s_wready  = take_wr;
    assign s_arready = take_rd;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= S_IDLE;
            psel     <= 1'b0; penable <= 1'b0; pwrite <= 1'b0;
            paddr    <= 32'h0; pwdata <= 32'h0; pstrb <= 4'h0;
            s_bvalid <= 1'b0; s_bresp <= 2'b00;
            s_rvalid <= 1'b0; s_rresp <= 2'b00; s_rdata <= 32'h0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (take_wr) begin
                        paddr  <= s_awaddr; pwdata <= s_wdata; pstrb <= s_wstrb;
                        pwrite <= 1'b1;     psel   <= 1'b1;    state <= S_SETUP;
                    end else if (take_rd) begin
                        paddr  <= s_araddr; pstrb  <= 4'h0;
                        pwrite <= 1'b0;     psel   <= 1'b1;    state <= S_SETUP;
                    end
                end
                S_SETUP: begin                      // one clock, PENABLE = 0
                    penable <= 1'b1;
                    state   <= S_ACCESS;
                end
                S_ACCESS: if (pready) begin         // slave finished
                    psel    <= 1'b0;
                    penable <= 1'b0;
                    if (pwrite) begin
                        s_bvalid <= 1'b1;
                        s_bresp  <= pslverr ? 2'b10 : 2'b00;
                    end else begin
                        s_rvalid <= 1'b1;
                        s_rdata  <= prdata;
                        s_rresp  <= pslverr ? 2'b10 : 2'b00;
                    end
                    state <= S_RESP;
                end
                S_RESP: begin
                    if (s_bvalid && s_bready) begin s_bvalid <= 1'b0; state <= S_IDLE; end
                    if (s_rvalid && s_rready) begin s_rvalid <= 1'b0; state <= S_IDLE; end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
