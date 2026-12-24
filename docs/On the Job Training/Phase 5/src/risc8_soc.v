// =============================================================================
// File        : risc8_soc.v
// Module      : risc8_soc
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : The SoC without its program memory and reset synchronizer, so
//               the same block is used by the ASIC chip (risc8_soc_top: case
//               ROM) and by the PYNQ-Z2 design (p5_pynq_core: loadable RAM).
//
//    instr port <- cpu_core (gated clock) -> axil_master --AXI4-Lite--+ m0
//                                    dma8 (Rev 2) --AXI4-Lite--------+ m1
//                                                                     |
//                                          axil_arbiter (round robin, Rev 2)
//                                                                     |
//                        +------------- axil_interconnect ------------+ (timeout, Rev 2)
//                        |                     |                      |
//              0x00 axil_ram (16 B)   0x10 axil_tadc (P3 Timer+ADC)  0xC0 axil2apb
//                                                                     |  APB
//         0xC0 dma8 regs - 0xD0 apb_sysctl - 0xE0 apb_gpio - 0xF0 apb_uart (P4)
//    any other address -> default slave in the interconnect -> DECERR
//
//   Interrupt (Rev 2): apb_sysctl collects Timer/ADC, UART, bus error and DMA
//   done (level sources, one enable each; reset value: Timer/ADC and UART on,
//   so the rev 1 firmware runs unchanged). Vector 0x10.
//   bus_err   : 1 for good after any response that is not OKAY (CPU or DMA);
//               apb_sysctl keeps the address and the cause of the first one.
//   Clock gate (Rev 2): the CPU core runs on a gated clock that stops while
//               the core sleeps in WFI (or is halted) with an empty pipeline
//               and no interrupt is pending (cpu_core.cg_idle).
//   Clock balance (Rev 3, optional since Rev 3.1): with `define P5_AON_ICG
//               every other flip-flop runs on clk_aon, the output of a second
//               ICG cell whose enable is tied to 1, so both clock branches
//               start with the same cell. It helps the 2023 CTS of OpenLane 2
//               (flip-flop skew 0.886 -> 0.229 ns at tt) but not the CTS of
//               LibreLane 3, which already balances the two branches (Rev 2:
//               0.072 ns, with the second ICG: 0.173 ns). Default (Rev 3.1):
//               clk_aon = clk, the Rev 2 clocking.
// Ports       :
//   clk, rst_n           in   clock; reset (active low, already synchronized)
//   imem_addr[7:0]       out  instruction address (= PC)
//   imem_data[15:0]      in   instruction word (combinational memory)
//   uart_rx / uart_tx    in/out  serial port (115200 baud with CLKS_PER_BIT)
//   gpio_out[7:0]        out  GPIO output register (LEDs)
//   gpio_in[7:0]         in   GPIO inputs (buttons, switches), asynchronous
//   pwm_out              out  timer PWM
//   adc_sample           out  1 = sample-and-hold tracks the input
//   adc_ch[1:0]          out  analog multiplexer channel
//   adc_dac[7:0]         out  trial code for the DAC
//   adc_cmp              in   comparator: 1 = held input >= DAC voltage
//   irq_out              out  the CPU interrupt request (observation)
//   bus_err              out  sticky: a SLVERR or DECERR was seen
//   halted               out  1 after HLT
//   dbg_retire/freeze/stall/flush/sleep out  pipeline events (perf counters)
//   clk_aon              out  Rev 3: the always on branch of the clock, for
//                             the reset synchronizer in risc8_soc_top
// =============================================================================
`default_nettype none

module risc8_soc #(
    parameter CLKS_PER_BIT = 868                    // 100 MHz / 115200 baud
) (
    input  wire        clk,
    input  wire        rst_n,
    output wire [7:0]  imem_addr,
    input  wire [15:0] imem_data,
    input  wire        uart_rx,
    output wire        uart_tx,
    output wire [7:0]  gpio_out,
    input  wire [7:0]  gpio_in,
    output wire        pwm_out,
    output wire        adc_sample,
    output wire [1:0]  adc_ch,
    output wire [7:0]  adc_dac,
    input  wire        adc_cmp,
    output wire        irq_out,
    output reg         bus_err,
    output wire        halted,
    output wire        dbg_retire,
    output wire        dbg_freeze,
    output wire        dbg_stall,
    output wire        dbg_flush,
    output wire        dbg_sleep,
    output wire        clk_aon                      // Rev 3: clock of everything but the CPU
);

    // On-board debug (rev 2): with `define P5_ILA (Vivado build only) these nets
    // get mark_debug and fpga/build_pynq.tcl connects them to an ILA, so the
    // same bus story as in GTKWave can be captured on the PYNQ-Z2.
`ifdef P5_ILA
  `define P5_DBG (* mark_debug = "true" *)
`else
  `define P5_DBG
`endif
    // ---------------- CPU (Phase 4 core with the P5 data port) ----------------
    `P5_DBG wire [7:0]  daddr, dwdata, drdata;
    `P5_DBG wire        dreq, dwe, ddone;
    wire        irq_tadc, irq_uart;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [15:0] ex_instr;                           // trace only
    wire [7:0]  wb_data;
    wire        zf, cf;
    /* verilator lint_on UNUSEDSIGNAL */

    assign irq_out = cpu_irq;

    // ---------------- Rev 3: always on clock branch (option) ----------------
`ifdef P5_AON_ICG
    clock_gate u_cg_aon (.clk (clk), .en (1'b1), .test_en (1'b0), .gclk (clk_aon));
`else
    assign clk_aon = clk;
`endif

    // ---------------- Rev 2: clock gate of the CPU core ----------------
    wire        cpu_irq, cg_idle, cpu_clk;
    wire        cg_en = ~cg_idle | cpu_irq | ~rst_n;
    clock_gate u_cg (.clk (clk), .en (cg_en), .test_en (1'b0), .gclk (cpu_clk));

    cpu_core #(.IRQ_VECTOR(8'h10)) u_cpu (
        .clk (cpu_clk), .rst (~rst_n),
        .pc_out (imem_addr), .instr_in (imem_data),
        .dreq (dreq), .dwe (dwe), .daddr (daddr), .dwdata (dwdata),
        .ddone (ddone), .drdata (drdata),
        .irq (cpu_irq), .halted (halted),
        .instr_out (ex_instr), .wb_data_out (wb_data), .zero_out (zf), .carry_out (cf),
        .dbg_retire (dbg_retire), .dbg_freeze (dbg_freeze), .dbg_stall (dbg_stall),
        .dbg_flush (dbg_flush), .dbg_sleep (dbg_sleep), .cg_idle (cg_idle)
    );

    // ---------------- AXI4-Lite master (the CPU's data port) ----------------
    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [2:0]  awprot, arprot;
    wire [3:0]  wstrb;
    `P5_DBG wire [1:0]  bresp, rresp;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [1:0]  last_resp;                          // debug only
    /* verilator lint_on UNUSEDSIGNAL */
    `P5_DBG wire        awvalid, awready, wvalid, wready, bvalid, bready;
    `P5_DBG wire        arvalid, arready, rvalid, rready;

    axil_master u_axim (
        .clk (clk_aon), .rst_n (rst_n),
        .req (dreq), .we (dwe), .addr (daddr), .wdata (dwdata), .done (ddone), .rdata (drdata),
        .m_awaddr (awaddr), .m_awprot (awprot), .m_awvalid (awvalid), .m_awready (awready),
        .m_wdata (wdata), .m_wstrb (wstrb), .m_wvalid (wvalid), .m_wready (wready),
        .m_bresp (bresp), .m_bvalid (bvalid), .m_bready (bready),
        .m_araddr (araddr), .m_arprot (arprot), .m_arvalid (arvalid), .m_arready (arready),
        .m_rdata (rdata), .m_rresp (rresp), .m_rvalid (rvalid), .m_rready (rready),
        .last_resp (last_resp)
    );

    // ---------------- Rev 2: DMA (second master) ----------------
    wire [31:0] dm_awaddr, dm_wdata, dm_araddr, dm_rdata;
    wire [2:0]  dm_awprot, dm_arprot;
    wire [3:0]  dm_wstrb;
    wire [1:0]  dm_bresp, dm_rresp;
    wire        dm_awvalid, dm_awready, dm_wvalid, dm_wready, dm_bvalid, dm_bready;
    wire        dm_arvalid, dm_arready, dm_rvalid, dm_rready;
    wire [31:0] prdata_dma;
    wire        psel_dma, pready_dma, pslverr_dma, irq_dma;

    // ---------------- Rev 2: arbiter -> fabric ----------------
    wire [31:0] f_awaddr, f_wdata, f_araddr, f_rdata;
    wire [2:0]  f_awprot, f_arprot;
    wire [3:0]  f_wstrb;
    wire [1:0]  f_bresp, f_rresp;
    wire        f_awvalid, f_awready, f_wvalid, f_wready, f_bvalid, f_bready;
    wire        f_arvalid, f_arready, f_rvalid, f_rready;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        wr_lock, rd_lock;                   // observation only
    /* verilator lint_on UNUSEDSIGNAL */
    wire        wr_owner, rd_owner;

    axil_arbiter u_arb (
        .clk (clk_aon), .rst_n (rst_n),
        .s0_awaddr (awaddr), .s0_awprot (awprot), .s0_awvalid (awvalid), .s0_awready (awready),
        .s0_wdata (wdata), .s0_wstrb (wstrb), .s0_wvalid (wvalid), .s0_wready (wready),
        .s0_bresp (bresp), .s0_bvalid (bvalid), .s0_bready (bready),
        .s0_araddr (araddr), .s0_arprot (arprot), .s0_arvalid (arvalid), .s0_arready (arready),
        .s0_rdata (rdata), .s0_rresp (rresp), .s0_rvalid (rvalid), .s0_rready (rready),
        .s1_awaddr (dm_awaddr), .s1_awprot (dm_awprot), .s1_awvalid (dm_awvalid), .s1_awready (dm_awready),
        .s1_wdata (dm_wdata), .s1_wstrb (dm_wstrb), .s1_wvalid (dm_wvalid), .s1_wready (dm_wready),
        .s1_bresp (dm_bresp), .s1_bvalid (dm_bvalid), .s1_bready (dm_bready),
        .s1_araddr (dm_araddr), .s1_arprot (dm_arprot), .s1_arvalid (dm_arvalid), .s1_arready (dm_arready),
        .s1_rdata (dm_rdata), .s1_rresp (dm_rresp), .s1_rvalid (dm_rvalid), .s1_rready (dm_rready),
        .m_awaddr (f_awaddr), .m_awprot (f_awprot), .m_awvalid (f_awvalid), .m_awready (f_awready),
        .m_wdata (f_wdata), .m_wstrb (f_wstrb), .m_wvalid (f_wvalid), .m_wready (f_wready),
        .m_bresp (f_bresp), .m_bvalid (f_bvalid), .m_bready (f_bready),
        .m_araddr (f_araddr), .m_arprot (f_arprot), .m_arvalid (f_arvalid), .m_arready (f_arready),
        .m_rdata (f_rdata), .m_rresp (f_rresp), .m_rvalid (f_rvalid), .m_rready (f_rready),
        .wr_owner (wr_owner), .rd_owner (rd_owner), .wr_lock (wr_lock), .rd_lock (rd_lock)
    );

    // ---------------- Rev 2: error capture on the fabric (CPU or DMA) ----------------
    wire        b_to, r_to;
    wire [2:0]  iso;
    reg  [7:0]  wr_addr_q, rd_addr_q;               // address of the transfer in flight
    always @(posedge clk_aon or negedge rst_n) begin
        if (!rst_n) begin
            wr_addr_q <= 8'h00; rd_addr_q <= 8'h00;
        end else begin
            if (f_awvalid && f_awready) wr_addr_q <= f_awaddr[7:0];
            if (f_arvalid && f_arready) rd_addr_q <= f_araddr[7:0];
        end
    end
    wire        b_err = f_bvalid && f_bready && (f_bresp != 2'b00);
    wire        r_err = f_rvalid && f_rready && (f_rresp != 2'b00);

    // sticky error flag: any response that is not OKAY (CPU or DMA)
    always @(posedge clk_aon or negedge rst_n) begin
        if (!rst_n)
            bus_err <= 1'b0;
        else if (b_err || r_err)
            bus_err <= 1'b1;
    end

    // ---------------- interconnect ----------------
    wire [31:0] x_awaddr, x_wdata, x_araddr;
    wire [3:0]  x_wstrb;
    wire [2:0]  x_awvalid, x_awready, x_wvalid, x_wready, x_bvalid, x_bready;
    wire [2:0]  x_arvalid, x_arready, x_rvalid, x_rready;
    wire [1:0]  bresp0, bresp1, bresp2, rresp0, rresp1, rresp2;
    wire [31:0] rdata0, rdata1, rdata2;

    axil_interconnect u_xbar (
        .clk (clk_aon), .rst_n (rst_n),
        .s_awaddr (f_awaddr), .s_awprot (f_awprot), .s_awvalid (f_awvalid), .s_awready (f_awready),
        .s_wdata (f_wdata), .s_wstrb (f_wstrb), .s_wvalid (f_wvalid), .s_wready (f_wready),
        .s_bresp (f_bresp), .s_bvalid (f_bvalid), .s_bready (f_bready),
        .s_araddr (f_araddr), .s_arprot (f_arprot), .s_arvalid (f_arvalid), .s_arready (f_arready),
        .s_rdata (f_rdata), .s_rresp (f_rresp), .s_rvalid (f_rvalid), .s_rready (f_rready),
        .s_bto (b_to), .s_rto (r_to), .iso (iso),
        .m_awaddr (x_awaddr), .m_wdata (x_wdata), .m_wstrb (x_wstrb), .m_araddr (x_araddr),
        .m_awvalid (x_awvalid), .m_awready (x_awready),
        .m_wvalid (x_wvalid), .m_wready (x_wready),
        .m_bvalid (x_bvalid), .m_bready (x_bready),
        .m_bresp ({bresp2, bresp1, bresp0}),
        .m_arvalid (x_arvalid), .m_arready (x_arready),
        .m_rvalid (x_rvalid), .m_rready (x_rready),
        .m_rresp ({rresp2, rresp1, rresp0}),
        .m_rdata ({rdata2, rdata1, rdata0})
    );

    // ---------------- slave 0: data RAM, 0x00 - 0x0F ----------------
    axil_ram u_ram (
        .clk (clk_aon), .rst_n (rst_n),
        .s_awaddr (x_awaddr), .s_awvalid (x_awvalid[0]), .s_awready (x_awready[0]),
        .s_wdata (x_wdata), .s_wstrb (x_wstrb), .s_wvalid (x_wvalid[0]), .s_wready (x_wready[0]),
        .s_bresp (bresp0), .s_bvalid (x_bvalid[0]), .s_bready (x_bready[0]),
        .s_araddr (x_araddr), .s_arvalid (x_arvalid[0]), .s_arready (x_arready[0]),
        .s_rdata (rdata0), .s_rresp (rresp0), .s_rvalid (x_rvalid[0]), .s_rready (x_rready[0])
    );

    // ---------------- slave 1: Phase 3 Timer + ADC, 0x10 - 0x1F ----------------
    axil_tadc #(.CMP_SYNC(1)) u_tadc (
        .clk (clk_aon), .rst_n (rst_n),
        .s_awaddr (x_awaddr), .s_awvalid (x_awvalid[1]), .s_awready (x_awready[1]),
        .s_wdata (x_wdata), .s_wstrb (x_wstrb), .s_wvalid (x_wvalid[1]), .s_wready (x_wready[1]),
        .s_bresp (bresp1), .s_bvalid (x_bvalid[1]), .s_bready (x_bready[1]),
        .s_araddr (x_araddr), .s_arvalid (x_arvalid[1]), .s_arready (x_arready[1]),
        .s_rdata (rdata1), .s_rresp (rresp1), .s_rvalid (x_rvalid[1]), .s_rready (x_rready[1]),
        .irq (irq_tadc), .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (adc_cmp)
    );

    // ---------------- slave 2: AXI4-Lite to APB bridge, 0xC0 - 0xFF ----------------
    wire [31:0] paddr, pwdata, prdata_uart, prdata_gpio, prdata_sys;
    wire [3:0]  pstrb;
    wire        pwrite, penable, psel_uart, psel_gpio, psel_sys;
    wire        pready_uart, pslverr_uart, pready_gpio, pslverr_gpio, pready_sys, pslverr_sys;

    axil2apb u_bridge (
        .clk (clk_aon), .rst_n (rst_n),
        .s_awaddr (x_awaddr), .s_awvalid (x_awvalid[2]), .s_awready (x_awready[2]),
        .s_wdata (x_wdata), .s_wstrb (x_wstrb), .s_wvalid (x_wvalid[2]), .s_wready (x_wready[2]),
        .s_bresp (bresp2), .s_bvalid (x_bvalid[2]), .s_bready (x_bready[2]),
        .s_araddr (x_araddr), .s_arvalid (x_arvalid[2]), .s_arready (x_arready[2]),
        .s_rdata (rdata2), .s_rresp (rresp2), .s_rvalid (x_rvalid[2]), .s_rready (x_rready[2]),
        .paddr (paddr), .pwrite (pwrite), .pwdata (pwdata), .pstrb (pstrb), .penable (penable),
        .psel_uart (psel_uart), .psel_gpio (psel_gpio), .psel_sys (psel_sys), .psel_dma (psel_dma),
        .prdata_uart (prdata_uart), .pready_uart (pready_uart), .pslverr_uart (pslverr_uart),
        .prdata_gpio (prdata_gpio), .pready_gpio (pready_gpio), .pslverr_gpio (pslverr_gpio),
        .prdata_sys (prdata_sys), .pready_sys (pready_sys), .pslverr_sys (pslverr_sys),
        .prdata_dma (prdata_dma), .pready_dma (pready_dma), .pslverr_dma (pslverr_dma)
    );

    // ---------------- Rev 2: APB 0xC0 DMA registers + engine ----------------
    dma8 u_dma (
        .clk (clk_aon), .rst_n (rst_n),
        .psel (psel_dma), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_dma), .pready (pready_dma), .pslverr (pslverr_dma),
        .m_awaddr (dm_awaddr), .m_awprot (dm_awprot), .m_awvalid (dm_awvalid), .m_awready (dm_awready),
        .m_wdata (dm_wdata), .m_wstrb (dm_wstrb), .m_wvalid (dm_wvalid), .m_wready (dm_wready),
        .m_bresp (dm_bresp), .m_bvalid (dm_bvalid), .m_bready (dm_bready),
        .m_araddr (dm_araddr), .m_arprot (dm_arprot), .m_arvalid (dm_arvalid), .m_arready (dm_arready),
        .m_rdata (dm_rdata), .m_rresp (dm_rresp), .m_rvalid (dm_rvalid), .m_rready (dm_rready),
        .irq (irq_dma)
    );

    // ---------------- Rev 2: APB 0xD0 system control (interrupts, errors) ----------------
    apb_sysctl u_sys (
        .clk (clk_aon), .rst_n (rst_n),
        .psel (psel_sys), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_sys), .pready (pready_sys), .pslverr (pslverr_sys),
        .src_tadc (irq_tadc), .src_uart (irq_uart), .src_dma (irq_dma),
        .err_evt (b_err | r_err),
        .err_addr (b_err ? wr_addr_q : rd_addr_q),
        .err_write (b_err),
        .err_master (b_err ? wr_owner : rd_owner),
        .err_timeout (b_err ? b_to : r_to),
        .err_resp (b_err ? f_bresp : f_rresp),
        .err_dual (b_err & r_err),
        .iso (iso),
        .irq (cpu_irq)
    );

    apb_uart #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart (
        .clk (clk_aon), .rst_n (rst_n),
        .psel (psel_uart), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_uart), .pready (pready_uart), .pslverr (pslverr_uart),
        .irq (irq_uart), .uart_rx (uart_rx), .uart_tx (uart_tx)
    );

    apb_gpio u_gpio (
        .clk (clk_aon), .rst_n (rst_n),
        .psel (psel_gpio), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_gpio), .pready (pready_gpio), .pslverr (pslverr_gpio),
        .gpio_out (gpio_out), .gpio_in (gpio_in)
    );

endmodule

`default_nettype wire
