// =============================================================================
// File        : tb_xbar.v
// Module      : tb_xbar
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Stress test of the AXI4-Lite fabric with a GENERIC master, the
//               kind of master the SoC's own axil_master never is (it always
//               raises AW and W together and is always ready for B and R).
//               Fabric = axil_interconnect + axil_ram + axil_tadc + axil2apb +
//               dma8 (registers) + apb_sysctl + apb_gpio + apb_uart, wired as
//               in risc8_soc (Rev 2 map: APB window 0xC0 - 0xFF).
//   The bus functional model sends every write in one of three orders
//   (AW first, W first, together) with random gaps, random WSTRB (also 0000),
//   random 32-bit addresses (also with upper bits set), and holds BREADY /
//   RREADY low for a random time (back-pressure).
//   Phase A: 1500 transfers one at a time, every response and every read byte
//            checked against a model (RAM bytes, TADC PRESC/LOAD/CMP, GPIO OUT,
//            UART IRQ_EN, the error rules of each slave).
//   Phase B: a writer and a reader at the same time (the interconnect keeps
//            one write and one read in flight independently), on disjoint
//            addresses so the model stays exact.
//   Phase C (Rev 2): bus timeout. A slave is made to hang with force (no
//            AWREADY, no RVALID, no BVALID): the master still gets SLVERR
//            within the timeout, the slave is isolated (later transfers to it
//            get SLVERR at once, without reaching it), the other slaves work.
//   Checkers: AXI on the master port and on the 3 slave ports, APB. In
//   phase C only the master port must stay clean (isolation drops VALID on
//   the stuck slave port on purpose).
//   With the rev 1 interconnect (W routed by a stale AWADDR) phases A and B
//   fail (measured with the rev 1 file before the Rev 2 ports were added:
//   the master deadlocks); with rev 2 they pass.
// =============================================================================
`timescale 1ns / 1ps

module tb_xbar;
    reg clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // ---------------- master port ----------------
    reg  [31:0] awaddr = 0, wdata = 0, araddr = 0;
    reg  [3:0]  wstrb = 0;
    reg         awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;
    // ---------------- fabric (as in risc8_soc) ----------------
    wire [31:0] x_awaddr, x_wdata, x_araddr;
    wire [3:0]  x_wstrb;
    wire [2:0]  x_awvalid, x_awready, x_wvalid, x_wready, x_bvalid, x_bready;
    wire [2:0]  x_arvalid, x_arready, x_rvalid, x_rready;
    wire [1:0]  bresp0, bresp1, bresp2, rresp0, rresp1, rresp2;
    wire [31:0] rdata0, rdata1, rdata2;
    wire        irq_tadc, irq_uart, pwm_out, adc_sample, uart_tx;
    wire [1:0]  adc_ch;
    wire [7:0]  adc_dac, gpio_out;
    reg  [7:0]  gpio_in = 8'h5A;

    axil_interconnect u_xbar (
        .clk (clk), .rst_n (rst_n),
        .s_awaddr (awaddr), .s_awprot (3'b000), .s_awvalid (awvalid), .s_awready (awready),
        .s_wdata (wdata), .s_wstrb (wstrb), .s_wvalid (wvalid), .s_wready (wready),
        .s_bresp (bresp), .s_bvalid (bvalid), .s_bready (bready),
        .s_araddr (araddr), .s_arprot (3'b000), .s_arvalid (arvalid), .s_arready (arready),
        .s_rdata (rdata), .s_rresp (rresp), .s_rvalid (rvalid), .s_rready (rready),
        .m_awaddr (x_awaddr), .m_wdata (x_wdata), .m_wstrb (x_wstrb), .m_araddr (x_araddr),
        .m_awvalid (x_awvalid), .m_awready (x_awready), .m_wvalid (x_wvalid), .m_wready (x_wready),
        .m_bvalid (x_bvalid), .m_bready (x_bready), .m_bresp ({bresp2, bresp1, bresp0}),
        .m_arvalid (x_arvalid), .m_arready (x_arready), .m_rvalid (x_rvalid), .m_rready (x_rready),
        .m_rresp ({rresp2, rresp1, rresp0}), .m_rdata ({rdata2, rdata1, rdata0}),
        .s_bto (s_bto), .s_rto (s_rto), .iso (iso));
    axil_ram u_ram (
        .clk (clk), .rst_n (rst_n),
        .s_awaddr (x_awaddr), .s_awvalid (x_awvalid[0]), .s_awready (x_awready[0]),
        .s_wdata (x_wdata), .s_wstrb (x_wstrb), .s_wvalid (x_wvalid[0]), .s_wready (x_wready[0]),
        .s_bresp (bresp0), .s_bvalid (x_bvalid[0]), .s_bready (x_bready[0]),
        .s_araddr (x_araddr), .s_arvalid (x_arvalid[0]), .s_arready (x_arready[0]),
        .s_rdata (rdata0), .s_rresp (rresp0), .s_rvalid (x_rvalid[0]), .s_rready (x_rready[0]));
    axil_tadc #(.CMP_SYNC(1)) u_tadc (
        .clk (clk), .rst_n (rst_n),
        .s_awaddr (x_awaddr), .s_awvalid (x_awvalid[1]), .s_awready (x_awready[1]),
        .s_wdata (x_wdata), .s_wstrb (x_wstrb), .s_wvalid (x_wvalid[1]), .s_wready (x_wready[1]),
        .s_bresp (bresp1), .s_bvalid (x_bvalid[1]), .s_bready (x_bready[1]),
        .s_araddr (x_araddr), .s_arvalid (x_arvalid[1]), .s_arready (x_arready[1]),
        .s_rdata (rdata1), .s_rresp (rresp1), .s_rvalid (x_rvalid[1]), .s_rready (x_rready[1]),
        .irq (irq_tadc), .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (1'b0));
    wire [31:0] paddr, pwdata, prdata_uart, prdata_gpio, prdata_sys, prdata_dma;
    wire [3:0]  pstrb;
    wire        pwrite, penable, psel_uart, psel_gpio, pready_uart, pslverr_uart, pready_gpio, pslverr_gpio;
    wire        psel_sys, psel_dma, pready_sys, pslverr_sys, pready_dma, pslverr_dma, irq_sys, irq_dma;
    wire        s_bto, s_rto;
    wire [2:0]  iso;
    axil2apb u_bridge (
        .clk (clk), .rst_n (rst_n),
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
        .prdata_dma (prdata_dma), .pready_dma (pready_dma), .pslverr_dma (pslverr_dma));
    // DMA registers only: its master port answers nothing (START is never written here)
    /* verilator lint_off UNUSEDSIGNAL */
    wire [31:0] dm_awaddr, dm_wdata, dm_araddr;
    wire [2:0]  dm_awprot, dm_arprot;
    wire [3:0]  dm_wstrb;
    wire        dm_awvalid, dm_wvalid, dm_bready, dm_arvalid, dm_rready;
    /* verilator lint_on UNUSEDSIGNAL */
    dma8 u_dma (
        .clk (clk), .rst_n (rst_n),
        .psel (psel_dma), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_dma), .pready (pready_dma), .pslverr (pslverr_dma),
        .m_awaddr (dm_awaddr), .m_awprot (dm_awprot), .m_awvalid (dm_awvalid), .m_awready (1'b0),
        .m_wdata (dm_wdata), .m_wstrb (dm_wstrb), .m_wvalid (dm_wvalid), .m_wready (1'b0),
        .m_bresp (2'b00), .m_bvalid (1'b0), .m_bready (dm_bready),
        .m_araddr (dm_araddr), .m_arprot (dm_arprot), .m_arvalid (dm_arvalid), .m_arready (1'b0),
        .m_rdata (32'h0), .m_rresp (2'b00), .m_rvalid (1'b0), .m_rready (dm_rready),
        .irq (irq_dma));
    apb_sysctl u_sys (
        .clk (clk), .rst_n (rst_n),
        .psel (psel_sys), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_sys), .pready (pready_sys), .pslverr (pslverr_sys),
        .src_tadc (irq_tadc), .src_uart (irq_uart), .src_dma (irq_dma),
        .err_evt (1'b0), .err_addr (8'h00), .err_write (1'b0), .err_master (1'b0),
        .err_timeout (1'b0), .err_resp (2'b00), .err_dual (1'b0), .iso (iso), .irq (irq_sys));
    apb_uart #(.CLKS_PER_BIT(16)) u_uart (
        .clk (clk), .rst_n (rst_n),
        .psel (psel_uart), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_uart), .pready (pready_uart), .pslverr (pslverr_uart),
        .irq (irq_uart), .uart_rx (1'b1), .uart_tx (uart_tx));
    apb_gpio u_gpio (
        .clk (clk), .rst_n (rst_n),
        .psel (psel_gpio), .penable (penable), .pwrite (pwrite), .paddr (paddr), .pwdata (pwdata),
        .pstrb (pstrb), .prdata (prdata_gpio), .pready (pready_gpio), .pslverr (pslverr_gpio),
        .gpio_out (gpio_out), .gpio_in (gpio_in));

    // ---------------- checkers on every interface ----------------
    axil_checker #(.NAME("XB m")) chk_m (
        .clk (clk), .rst_n (rst_n),
        .awaddr (awaddr), .awvalid (awvalid), .awready (awready), .wdata (wdata), .wstrb (wstrb),
        .wvalid (wvalid), .wready (wready), .bresp (bresp), .bvalid (bvalid), .bready (bready),
        .araddr (araddr), .arvalid (arvalid), .arready (arready), .rdata (rdata), .rresp (rresp),
        .rvalid (rvalid), .rready (rready));
    genvar g;
    generate for (g = 0; g < 3; g = g + 1) begin : g_chk
        wire [1:0]  br = (g == 0) ? bresp0 : (g == 1) ? bresp1 : bresp2;
        wire [1:0]  rr = (g == 0) ? rresp0 : (g == 1) ? rresp1 : rresp2;
        wire [31:0] rd = (g == 0) ? rdata0 : (g == 1) ? rdata1 : rdata2;
        axil_checker #(.NAME("XB slave")) chk (
            .clk (clk), .rst_n (rst_n),
            .awaddr (x_awaddr), .awvalid (x_awvalid[g]), .awready (x_awready[g]), .wdata (x_wdata),
            .wstrb (x_wstrb), .wvalid (x_wvalid[g]), .wready (x_wready[g]), .bresp (br),
            .bvalid (x_bvalid[g]), .bready (x_bready[g]), .araddr (x_araddr), .arvalid (x_arvalid[g]),
            .arready (x_arready[g]), .rdata (rd), .rresp (rr), .rvalid (x_rvalid[g]), .rready (x_rready[g]));
    end endgenerate
    apb_checker #(.NAME("XB APB"), .NS(4)) chk_apb (
        .clk (clk), .rst_n (rst_n), .psel_vec ({psel_dma, psel_sys, psel_gpio, psel_uart}), .pstrb (pstrb),
        .psel (psel_uart | psel_gpio | psel_sys | psel_dma), .penable (penable), .pwrite (pwrite),
        .paddr (paddr), .pwdata (pwdata), .pready (u_bridge.pready), .pslverr (u_bridge.pslverr));

    // ---------------- reference model ----------------
    reg  [7:0] ram [0:15];
    reg        ramv [0:15];                         // byte ever written
    reg  [7:0] tregs [0:15];                        // TADC regs 0x11..0x13 used
    reg  [7:0] m_gpio_out = 8'h00, m_uart_ien = 8'h00;
    reg  [7:0] m_dma [0:3];                         // Rev 2: SRC, DST, LEN, CTRL read value
    reg  [3:0] m_irq_en = 4'b0011;
    integer    errors = 0, seed = 7, n_w = 0, n_r = 0, n_dec = 0, n_slv = 0, n_wfirst = 0, n_awfirst = 0;

    function [1:0] exp_wr(input [31:0] a, input [3:0] s);   // expected BRESP
        begin
            if (a[31:8] != 0)                   exp_wr = 2'b11;
            else if (a[7:4] == 4'h0)            exp_wr = 2'b00;                     // RAM: any strobe
            else if (a[7:4] == 4'h1)            exp_wr = s[a[1:0]] ? 2'b00 : 2'b10; // TADC: lane addr[1:0]
            else if (a[7:4] == 4'hE)            exp_wr = (a[3:2] == 2'd0 && s[0]) ? 2'b00 : 2'b10;
            else if (a[7:4] == 4'hF)            exp_wr = s[0] ? 2'b00 : 2'b10;
            else if (a[7:4] == 4'hC)            exp_wr = s[0] ? 2'b00 : 2'b10;                       // DMA regs
            else if (a[7:4] == 4'hD)            exp_wr = (s[0] && (a[3:2] == 2'd1 || a[3:2] == 2'd2)) ? 2'b00 : 2'b10;
            else                                exp_wr = 2'b11;
        end
    endfunction

    task model_write(input [31:0] a, input [31:0] d, input [3:0] s);
        integer k;
        begin
            if (exp_wr(a, s) == 2'b00) begin
                if (a[7:4] == 4'h0) begin
                    for (k = 0; k < 4; k = k + 1)
                        if (s[k]) begin ram[{a[3:2], k[1:0]}] = d[8*k +: 8]; ramv[{a[3:2], k[1:0]}] = 1'b1; end
                end else if (a[7:4] == 4'h1)        tregs[a[3:0]] = d[8*a[1:0] +: 8];
                else if (a[7:4] == 4'hE)            m_gpio_out = d[7:0];
                else if (a[7:2] == 6'h3F)           m_uart_ien = {5'd0, d[2:0]};
                else if (a[7:4] == 4'hC)            m_dma[a[3:2]] = (a[3:2] == 2'd3) ? {4'h0, d[3:1], 1'b0} : d[7:0];
                else if (a[7:2] == 6'h35)           m_irq_en = d[3:0];
            end
        end
    endtask

    // ---------------- master BFM ----------------
    task automatic gap(input integer maxc); integer c; begin c = {$random(seed)} % (maxc + 1); repeat (c) @(posedge clk); end endtask

    task axi_write(input [31:0] a, input [31:0] d, input [3:0] s, input [1:0] order, output [1:0] r);
        reg aw_done, w_done;
        begin
            @(negedge clk);
            aw_done = 0; w_done = 0;
            // a payload is only meaningful while its VALID is 1: the channel that
            // starts later keeps junk on its wires until then (legal in AXI)
            if (order == 2'd1) begin wdata = d; wstrb = s; wvalid = 1; n_wfirst = n_wfirst + 1; end   // W first
            else if (order == 2'd2) begin awaddr = a; awvalid = 1; n_awfirst = n_awfirst + 1; end
            else begin awaddr = a; wdata = d; wstrb = s; awvalid = 1; wvalid = 1; end
            while (!(aw_done && w_done)) begin
                @(posedge clk);
                if (awvalid && awready) aw_done = 1;
                if (wvalid && wready)   w_done = 1;
                @(negedge clk);
                if (aw_done) awvalid = 0;
                if (w_done)  wvalid = 0;
                if (!aw_done && !awvalid) begin
                    if ({$random(seed)} % 3 == 0) begin awaddr = a; awvalid = 1; end   // the late channel joins
                    else awaddr = $random(seed);                                       // junk meanwhile
                end
                if (!w_done && !wvalid && ({$random(seed)} % 3 == 0)) begin wdata = d; wstrb = s; wvalid = 1; end
            end
            gap(4);                                         // back-pressure on B
            @(negedge clk); bready = 1;
            @(posedge clk); while (!bvalid) @(posedge clk);
            r = bresp;
            @(negedge clk); bready = 0;
            awaddr = $random(seed); wdata = $random(seed); wstrb = $random(seed);   // stale junk on idle wires
        end
    endtask

    task axi_read(input [31:0] a, output [31:0] d, output [1:0] r);
        begin
            @(negedge clk); araddr = a; arvalid = 1;
            @(posedge clk); while (!arready) @(posedge clk);
            @(negedge clk); arvalid = 0; araddr = $random(seed);
            gap(4);                                         // back-pressure on R
            @(negedge clk); rready = 1;
            @(posedge clk); while (!rvalid) @(posedge clk);
            d = rdata; r = rresp;
            @(negedge clk); rready = 0;
        end
    endtask

    function [31:0] rand_addr(input integer pick);
        reg [31:0] v;
        begin
            v = $random(seed);
            case (pick % 8)
                0, 1:    rand_addr = {24'h0, 4'h0, v[3:0]};               // RAM
                2:       rand_addr = {24'h0, 4'h1, 2'b00, v[1:0]} + 32'h1; // TADC 0x11..0x14
                3:       rand_addr = {24'h0, 4'hE, v[3:0]};               // GPIO (+ holes, lanes)
                4:       rand_addr = v[5] ? {24'h0, 8'hFC} + {30'd0, v[1:0]}    // UART IRQ_EN word
                                          : {24'h0, 3'b110, v[4:0]};             // Rev 2: DMA, SYSCTL
                5:       rand_addr = {24'h0, (8'h20 + v[7:0] % 8'hA0)};   // hole 0x20..0xBF
                6:       rand_addr = {v[31:8] | 24'h1, v[7:0]};           // upper bits set
                default: rand_addr = {24'h0, 4'h0, v[3:0]};
            endcase
        end
    endfunction

    task exp_rd(input [31:0] a, output [31:0] exp_d, output [1:0] r, output [3:0] known);
        begin
            known = 4'hF; exp_d = 0;
            if (a[31:8] != 0 || (a[7:4] > 4'h1 && a[7:4] < 4'hC)) begin r = 2'b11; end
            else if (a[7:4] == 4'hC) begin
                r = 2'b00; exp_d = {24'h0, m_dma[a[3:2]]};
            end else if (a[7:4] == 4'hD) begin
                r = 2'b00; exp_d = {24'h0, 1'b0, iso, m_irq_en};
                if (a[3:2] != 2'd1) known = 4'h0;                                // sources: not modeled
                else                known = 4'h1;
            end
            else if (a[7:4] == 4'h0) begin
                r = 2'b00;
                exp_d = {ram[{a[3:2], 2'd3}], ram[{a[3:2], 2'd2}], ram[{a[3:2], 2'd1}], ram[{a[3:2], 2'd0}]};
                known = {ramv[{a[3:2], 2'd3}], ramv[{a[3:2], 2'd2}], ramv[{a[3:2], 2'd1}], ramv[{a[3:2], 2'd0}]};
            end else if (a[7:4] == 4'h1) begin
                r = 2'b00; exp_d = {4{tregs[a[3:0]]}};
                if (a[3:0] < 4'h1 || a[3:0] > 4'h3) known = 4'h0;               // counter etc.: not modeled
            end else if (a[7:4] == 4'hE) begin
                r = (a[3:2] < 2'd2) ? 2'b00 : 2'b10;
                exp_d = (a[3:2] == 2'd0) ? {24'h0, m_gpio_out} : (a[3:2] == 2'd1) ? {24'h0, gpio_in} : 32'h0;
                if (r != 2'b00) known = 4'h0;
            end else begin
                r = 2'b00; exp_d = {24'h0, m_uart_ien};
                if (a[3:2] != 2'd3) known = 4'h0;                                // TX/STATUS/RX: not modeled
            end
        end
    endtask

    task check_read(input [31:0] a, input [31:0] d, input [1:0] r);
        reg [31:0] e; reg [1:0] er; reg [3:0] kn; integer k;
        begin
            exp_rd(a, e, er, kn);
            if (r !== er) begin
                if (errors < 12) $display("ERROR: read  %h: RRESP %b, expected %b", a, r, er);
                errors = errors + 1;
            end else if (r == 2'b00)
                for (k = 0; k < 4; k = k + 1)
                    if (kn[k] && d[8*k +: 8] !== e[8*k +: 8]) begin
                        if (errors < 12) $display("ERROR: read  %h: byte %0d = %h, expected %h", a, k, d[8*k +: 8], e[8*k +: 8]);
                        errors = errors + 1;
                    end
            if (r == 2'b11) n_dec = n_dec + 1; if (r == 2'b10) n_slv = n_slv + 1;
        end
    endtask

    // ---------------- test ----------------
    integer i, j;
    reg [31:0] a, d, rd_d;
    reg [3:0]  s;
    reg [1:0]  r, er;
    initial begin
        for (i = 0; i < 16; i = i + 1) begin ram[i] = 8'h00; ramv[i] = 1'b0; tregs[i] = 8'h00; end
        for (i = 0; i < 4; i = i + 1) m_dma[i] = 8'h00;
        tregs[1] = 8'h00; tregs[2] = 8'hFF; tregs[3] = 8'h80;                  // reset values PRESC/LOAD/CMP
        repeat (3) @(posedge clk); rst_n = 1'b1; repeat (3) @(posedge clk);

        // Phase A: one transfer at a time
        for (i = 0; i < 1500; i = i + 1) begin
            a = rand_addr($random(seed) & 32'h7FFFFFFF);
            if ({$random(seed)} % 2) begin
                d = $random(seed); s = $random(seed);
                if (a[7:4] == 4'h1 && {$random(seed)} % 2) s = 4'b1 << a[1:0];      // mostly legal TADC writes
                if (a[7:2] == 6'h33) d[0] = 1'b0;                                    // DMA CTRL: no START
                axi_write(a, d, s, {$random(seed)} % 3, r);
                er = exp_wr(a, s);
                if (r !== er) begin
                    if (errors < 12) $display("ERROR: write %h strb %b: BRESP %b, expected %b", a, s, r, er);
                    errors = errors + 1;
                end
                model_write(a, d, s);
                if (r == 2'b11) n_dec = n_dec + 1; if (r == 2'b10) n_slv = n_slv + 1;
                n_w = n_w + 1;
            end else begin
                axi_read(a, rd_d, r);
                check_read(a, rd_d, r);
                n_r = n_r + 1;
            end
            gap(2);
        end
        if (gpio_out !== m_gpio_out) begin $display("ERROR: gpio_out %h, model %h", gpio_out, m_gpio_out); errors = errors + 1; end
        $display("Phase A: %0d writes (%0d W first, %0d AW first), %0d reads, %0d DECERR, %0d SLVERR, %0d errors",
                 n_w, n_wfirst, n_awfirst, n_r, n_dec, n_slv, errors);

        // Phase B: writer on RAM words 0..1 + GPIO OUT, reader on RAM words 2..3 + TADC ID + GPIO IN
        fork
            begin : writer
                for (j = 0; j < 400; j = j + 1) begin : wl
                    reg [31:0] wa, wd; reg [3:0] ws; reg [1:0] wr;
                    wa = ({$random(seed)} % 4 == 0) ? 32'hE0 : ({$random(seed)} % 8);
                    wd = $random(seed); ws = (wa == 32'hE0) ? 4'b0001 : $random(seed);
                    axi_write(wa, wd, ws, {$random(seed)} % 3, wr);
                    if (wr !== 2'b00) begin $display("ERROR: phase B write %h: %b", wa, wr); errors = errors + 1; end
                    model_write(wa, wd, ws);
                end
            end
            begin : reader
                for (j = 0; j < 400; j = j + 1) begin : rl
                    reg [31:0] ra, rdd; reg [1:0] rr;
                    case ({$random(seed)} % 3)
                        0: ra = 32'h08 + ({$random(seed)} % 8);
                        1: ra = 32'h1F;
                        default: ra = 32'hE4;
                    endcase
                    axi_read(ra, rdd, rr);
                    if (ra == 32'h1F) begin
                        if (rr !== 2'b00 || rdd[7:0] !== 8'hA8) begin $display("ERROR: phase B ID read %h %b", rdd, rr); errors = errors + 1; end
                    end else check_read(ra, rdd, rr);
                end
            end
        join
        $display("Phase B: 400 writes and 400 reads in parallel, %0d errors so far", errors);

        chk_m.report; g_chk[0].chk.report; g_chk[1].chk.report; g_chk[2].chk.report; chk_apb.report;
        errors = errors + chk_m.errors + g_chk[0].chk.errors + g_chk[1].chk.errors + g_chk[2].chk.errors + chk_apb.errors;

        // Phase C (Rev 2): bus timeout and isolation
        begin : phase_c
            integer t0, m_err0, n_to;
            m_err0 = chk_m.errors; n_to = 0;
            // C1: TADC stops taking addresses (no AWREADY, no ARREADY)
            force x_awready[1] = 1'b0; force x_arready[1] = 1'b0; force x_wready[1] = 1'b0;
            t0 = $time;
            axi_write(32'h12, 32'h3C3C3C3C, 4'b0100, 2'd0, r);
            if (r !== 2'b10 || iso !== 3'b010) begin $display("ERROR: C1 write: %b iso %b", r, iso); errors = errors + 1; end
            if (($time - t0) / 10 > 40) begin $display("ERROR: C1 took %0d clocks", ($time - t0) / 10); errors = errors + 1; end
            $display("Phase C1: TADC hangs on AW -> SLVERR after %0d clocks, iso = %b", ($time - t0) / 10, iso);
            axi_read(32'h1F, rd_d, r);                    // isolated: SLVERR at once
            if (r !== 2'b10) begin $display("ERROR: C1 read of isolated TADC: %b", r); errors = errors + 1; end
            axi_read(32'hE4, rd_d, r);                    // GPIO still fine
            if (r !== 2'b00 || rd_d[7:0] !== gpio_in) begin $display("ERROR: C1 GPIO read %h %b", rd_d, r); errors = errors + 1; end
            // C2: RAM takes the read address but never answers on R
            force x_rvalid[0] = 1'b0;
            t0 = $time;
            axi_read(32'h04, rd_d, r);
            if (r !== 2'b10 || iso !== 3'b011) begin $display("ERROR: C2 read: %b iso %b", r, iso); errors = errors + 1; end
            $display("Phase C2: RAM hangs on R  -> SLVERR after %0d clocks, iso = %b", ($time - t0) / 10, iso);
            // C3: APB bridge takes AW and W but never answers on B
            force x_bvalid[2] = 1'b0;
            t0 = $time;
            axi_write(32'hE0, 32'h000000A5, 4'b0001, 2'd1, r);
            if (r !== 2'b10 || iso !== 3'b111) begin $display("ERROR: C3 write: %b iso %b", r, iso); errors = errors + 1; end
            $display("Phase C3: APB hangs on B  -> SLVERR after %0d clocks, iso = %b", ($time - t0) / 10, iso);
            axi_write(32'h00, 32'h11111111, 4'hF, 2'd2, r);   // every slave isolated: SLVERR
            if (r !== 2'b10) begin $display("ERROR: C3 write to isolated RAM: %b", r); errors = errors + 1; end
            axi_read(32'h40, rd_d, r);                        // a hole is still DECERR
            if (r !== 2'b11) begin $display("ERROR: C3 hole: %b", r); errors = errors + 1; end
            release x_awready[1]; release x_arready[1]; release x_wready[1];
            release x_rvalid[0]; release x_bvalid[2];
            if (chk_m.errors != m_err0) begin $display("ERROR: master port protocol errors in phase C"); errors = errors + 1; end
            $display("Phase C: master port clean (%0d protocol errors), %0d errors so far", chk_m.errors - m_err0, errors);
        end
        if (errors == 0) $display("PASS: tb_xbar, generic AXI4-Lite master on the fabric (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end
    initial begin #20_000_000; $display("ERROR: timeout (deadlock?)"); $finish; end
endmodule
