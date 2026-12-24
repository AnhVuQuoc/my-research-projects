// =============================================================================
// File        : axil_tadc.v
// Module      : axil_tadc
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : AXI4-Lite slave at 0x10..0x1F: the Phase 3 Timer + SAR ADC
//               block (timer_adc8_top, 16 registers) behind the course adapter
//               axil2reg8.
//
//     AXI4-Lite --> axil2reg8 (NREGS = 16) --reg8--> timer_adc8_top (Phase 3)
//                                                     timer8, sar_adc_ctrl,
//                                                     sync_fifo, apb_regs8
//
//   The Phase 3 block already has an APB register file (apb_regs8) that is
//   always ready, has a combinational read MUX and acts only in the ACCESS
//   phase (psel & penable). In Phase 3 the CPU drove it with psel = penable =
//   io_cs (timer_adc8_cpu_if). Here axil2reg8 gives one reg_wr or reg_rd
//   pulse per AXI transfer, and the same trick is used: psel = penable = that
//   pulse. A read of ADC_DATA (FIFO pop) therefore happens exactly once per LD.
//   P5 change inside the block: CMP_SYNC = 1 (adc_cmp is now a chip pin).
//
//   Register map = Phase 3 map, base 0x10:
//     0x10 TMR_CTRL  0x11 TMR_PRESC 0x12 TMR_LOAD  0x13 TMR_CMP   0x14 TMR_CNT
//     0x15 ADC_CTRL  0x16 ADC_SMP   0x17 ADC_DIV   0x18 THR_LO    0x19 THR_HI
//     0x1A ADC_DATA  0x1B ADC_RCH   0x1C ADC_STAT  0x1D IRQ_EN    0x1E IRQ_STAT
//     0x1F ID (= 0xA8)
// Ports       : s_* AXI4-Lite slave; irq; pwm_out; ADC pins adc_sample,
//               adc_ch[1:0], adc_dac[7:0] out, adc_cmp in
// =============================================================================
`default_nettype none

module axil_tadc #(
    parameter CMP_SYNC = 1
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] s_awaddr,  input  wire s_awvalid, output wire s_awready,
    input  wire [31:0] s_wdata,   input  wire [3:0] s_wstrb, input wire s_wvalid, output wire s_wready,
    output wire [1:0]  s_bresp,   output wire s_bvalid,  input  wire s_bready,
    input  wire [31:0] s_araddr,  input  wire s_arvalid, output wire s_arready,
    output wire [31:0] s_rdata,   output wire [1:0] s_rresp, output wire s_rvalid, input wire s_rready,
    // peripheral pins
    output wire        irq,
    output wire        pwm_out,
    output wire        adc_sample,
    output wire [1:0]  adc_ch,
    output wire [7:0]  adc_dac,
    input  wire        adc_cmp
);

    wire       reg_wr, reg_rd;
    wire [3:0] reg_addr;
    wire [7:0] reg_wdata, reg_rdata;
    /* verilator lint_off UNUSEDSIGNAL */
    wire       pready, pslverr;                     // always 1 / 0 in apb_regs8
    /* verilator lint_on UNUSEDSIGNAL */

    axil2reg8 #(.NREGS(16)) u_if (
        .clk (clk), .rst_n (rst_n),
        .s_awaddr (s_awaddr), .s_awvalid (s_awvalid), .s_awready (s_awready),
        .s_wdata  (s_wdata),  .s_wstrb   (s_wstrb),   .s_wvalid  (s_wvalid), .s_wready (s_wready),
        .s_bresp  (s_bresp),  .s_bvalid  (s_bvalid),  .s_bready  (s_bready),
        .s_araddr (s_araddr), .s_arvalid (s_arvalid), .s_arready (s_arready),
        .s_rdata  (s_rdata),  .s_rresp   (s_rresp),   .s_rvalid  (s_rvalid), .s_rready (s_rready),
        .reg_wr (reg_wr), .reg_rd (reg_rd), .reg_addr (reg_addr),
        .reg_wdata (reg_wdata), .reg_rdata (reg_rdata)
    );

    wire access = reg_wr | reg_rd;                  // one clock per AXI transfer

    timer_adc8_top #(.CMP_SYNC(CMP_SYNC)) u_tadc (
        .clk (clk), .rst_n (rst_n),
        .psel (access), .penable (access), .pwrite (reg_wr),
        .paddr (reg_addr), .pwdata (reg_wdata), .prdata (reg_rdata),
        .pready (pready), .pslverr (pslverr),
        .irq (irq), .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (adc_cmp)
    );

endmodule

`default_nettype wire
