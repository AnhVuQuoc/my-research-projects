// =============================================================================
// File        : tb_bus.v
// Module      : tb_bus
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Directed test of the bus fabric of risc8_soc, without the CPU
//               program. The CPU runs HLT (imem_data = 0xF000), so it never
//               asks for the bus; the testbench then drives the CPU side of
//               axil_master (req, we, addr, wdata -> done, rdata) with force,
//               like a bus functional model. Every transfer checks its data
//               and its response code, and measures its latency.
//   1 RAM      16 bytes written with a pattern and read back (byte lanes)
//   2 TADC     ID = 0xA8, TMR_LOAD write/read, ADC_DATA = 0 when empty
//   3 GPIO     OUT write/read, IN = gpio_in after the synchronizer,
//              write to IN -> SLVERR, read of 0xE8 (no register) -> SLVERR
//   4 UART     uart_tx looped to uart_rx: TXDATA 0x55 -> RX_VALID -> RXDATA
//              0x55, the read clears RX_VALID; IRQ_EN write/read; irq_out
//   5 DECERR   0x20, 0x7F, 0x80, 0xBF (reads) and 0xB0 (write): DECERR,
//              data 0, and the RAM is not touched (Rev 2: 0xC0 - 0xDF is
//              now DMA and SYSCTL, so the holes moved to 0xBF and 0xB0)
//   6 latency  clocks from req to done for each slave (table for the guide)
//   Rev 2:
//   7 SYSCTL   error capture (first error kept, OVF on the next one, W1C),
//              read-only registers refuse writes, interrupt mask on irq_out
//   8 DMA      RAM -> RAM copy (8 bytes), RAM -> GPIO OUT with a fixed
//              destination, register writes refused while BUSY, a copy from
//              a hole stops with ERR and the capture shows MASTER = DMA,
//              DMA done interrupt through the interrupt controller
//   Run also with -DAPB_WAIT and -DAXI_WAIT: same results, longer latency.
// =============================================================================
`timescale 1ns / 1ps

module tb_bus;
    localparam CPB = 16;
    reg        clk = 1'b0, rst_n = 1'b0;
    reg  [7:0] gpio_in = 8'h00;
    wire       uart_tx, pwm_out, adc_sample, irq_out, bus_err, halted;
    wire [7:0] gpio_out, adc_dac, imem_addr;
    wire [1:0] adc_ch;
    wire       d_retire, d_freeze, d_stall, d_flush, d_sleep;
    always #5 clk = ~clk;

    risc8_soc #(.CLKS_PER_BIT(CPB)) dut (
        .clk (clk), .rst_n (rst_n),
        .imem_addr (imem_addr), .imem_data (16'hF000),          // HLT everywhere
        .uart_rx (uart_tx), .uart_tx (uart_tx),                 // loopback
        .gpio_out (gpio_out), .gpio_in (gpio_in),
        .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (1'b0),
        .irq_out (irq_out), .bus_err (bus_err), .halted (halted),
        .dbg_retire (d_retire), .dbg_freeze (d_freeze), .dbg_stall (d_stall),
        .dbg_flush (d_flush), .dbg_sleep (d_sleep)
    );

    axil_checker #(.NAME("AXI m")) chk_m (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.awaddr), .awvalid (dut.awvalid), .awready (dut.awready),
        .wdata (dut.wdata), .wstrb (dut.wstrb), .wvalid (dut.wvalid), .wready (dut.wready),
        .bresp (dut.bresp), .bvalid (dut.bvalid), .bready (dut.bready),
        .araddr (dut.araddr), .arvalid (dut.arvalid), .arready (dut.arready),
        .rdata (dut.rdata), .rresp (dut.rresp), .rvalid (dut.rvalid), .rready (dut.rready));
    axil_checker #(.NAME("AXI dma")) chk_d (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.dm_awaddr), .awvalid (dut.dm_awvalid), .awready (dut.dm_awready),
        .wdata (dut.dm_wdata), .wstrb (dut.dm_wstrb), .wvalid (dut.dm_wvalid), .wready (dut.dm_wready),
        .bresp (dut.dm_bresp), .bvalid (dut.dm_bvalid), .bready (dut.dm_bready),
        .araddr (dut.dm_araddr), .arvalid (dut.dm_arvalid), .arready (dut.dm_arready),
        .rdata (dut.dm_rdata), .rresp (dut.dm_rresp), .rvalid (dut.dm_rvalid), .rready (dut.dm_rready));
    axil_checker #(.NAME("AXI fab")) chk_f (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.f_awaddr), .awvalid (dut.f_awvalid), .awready (dut.f_awready),
        .wdata (dut.f_wdata), .wstrb (dut.f_wstrb), .wvalid (dut.f_wvalid), .wready (dut.f_wready),
        .bresp (dut.f_bresp), .bvalid (dut.f_bvalid), .bready (dut.f_bready),
        .araddr (dut.f_araddr), .arvalid (dut.f_arvalid), .arready (dut.f_arready),
        .rdata (dut.f_rdata), .rresp (dut.f_rresp), .rvalid (dut.f_rvalid), .rready (dut.f_rready));
    wire       apb_any = dut.psel_uart | dut.psel_gpio | dut.psel_sys | dut.psel_dma;
    apb_checker #(.NAME("APB"), .NS(4)) chk_apb (
        .clk (clk), .rst_n (rst_n),
        .psel_vec ({dut.psel_dma, dut.psel_sys, dut.psel_gpio, dut.psel_uart}), .pstrb (dut.pstrb),
        .psel (apb_any), .penable (dut.penable),
        .pwrite (dut.pwrite), .paddr (dut.paddr), .pwdata (dut.pwdata),
        .pready (dut.u_bridge.pready), .pslverr (dut.u_bridge.pslverr));

    // ---------------- bus functional model on the CPU side of axil_master ----------------
    integer    errors = 0, lat;
    reg  [7:0] rd;
    reg  [1:0] resp;

    task xfer(input w, input [7:0] a, input [7:0] wd);
        begin
            @(negedge clk);
            force dut.dreq = 1'b1; force dut.dwe = w; force dut.daddr = a; force dut.dwdata = wd;
            lat = 0;
            @(posedge clk);
            while (dut.ddone !== 1'b1) begin lat = lat + 1; @(posedge clk); end
            lat = lat + 1;
            rd   = dut.drdata;
            #1 resp = dut.u_axim.last_resp;
            @(negedge clk);
            force dut.dreq = 1'b0;
        end
    endtask

    task expect_resp(input [1:0] r, input [8*24-1:0] what);
        if (resp !== r) begin
            $display("ERROR: %0s: response %b, expected %b", what, resp, r); errors = errors + 1;
        end
    endtask

    task wr(input [7:0] a, input [7:0] d, input [1:0] r);
        begin
            xfer(1'b1, a, d);
            expect_resp(r, "write");
        end
    endtask

    task rd_chk(input [7:0] a, input [7:0] d, input [1:0] r);
        begin
            xfer(1'b0, a, 8'h00);
            expect_resp(r, "read");
            if (rd !== d) begin
                $display("ERROR: read 0x%02h = 0x%02h, expected 0x%02h", a, rd, d); errors = errors + 1;
            end
        end
    endtask

    localparam OKAY = 2'b00, SLVERR = 2'b10, DECERR = 2'b11;
    integer i, lat_ram_w, lat_ram_r, lat_tadc_w, lat_tadc_r, lat_apb_w, lat_apb_r, lat_uart_w, lat_uart_r, lat_err;

    initial begin
        $dumpfile("tb_bus.vcd");
        $dumpvars(0, tb_bus);
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        wait (halted === 1'b1);                      // CPU stopped: the bus is ours
        repeat (3) @(posedge clk);

        // 1. RAM
        for (i = 0; i < 16; i = i + 1) wr(i, 8'hA0 ^ (i * 8'd17), OKAY);
        lat_ram_w = lat;
        for (i = 0; i < 16; i = i + 1) rd_chk(i, 8'hA0 ^ (i * 8'd17), OKAY);
        lat_ram_r = lat;

        // 2. TADC (Phase 3 block)
        rd_chk(8'h1F, 8'hA8, OKAY);
        lat_tadc_r = lat;
        wr(8'h12, 8'h3C, OKAY);
        lat_tadc_w = lat;
        rd_chk(8'h12, 8'h3C, OKAY);
        rd_chk(8'h1A, 8'h00, OKAY);                  // FIFO empty: ADC_DATA = 0

        // 3. GPIO
        wr(8'hE0, 8'h5A, OKAY);
        lat_apb_w = lat;
        if (gpio_out !== 8'h5A) begin $display("ERROR: gpio_out = 0x%02h", gpio_out); errors = errors + 1; end
        rd_chk(8'hE0, 8'h5A, OKAY);
        lat_apb_r = lat;
        gpio_in = 8'hC3;
        repeat (3) @(posedge clk);
        rd_chk(8'hE4, 8'hC3, OKAY);
        wr(8'hE4, 8'h00, SLVERR);                    // IN is read only
        rd_chk(8'hE8, 8'h00, SLVERR);                // no register there

        // 4. UART loopback
        wr(8'hFC, 8'h01, OKAY);                      // IRQ_EN = RX_VALID
        lat_uart_w = lat;
        rd_chk(8'hFC, 8'h01, OKAY);
        lat_uart_r = lat;
        wr(8'hF0, 8'h55, OKAY);                      // TXDATA
        rd = 8'h00;
        while (rd[1] !== 1'b1) xfer(1'b0, 8'hF4, 8'h00);   // wait for RX_VALID
        if (irq_out !== 1'b1) begin $display("ERROR: irq_out = 0 with RX_VALID"); errors = errors + 1; end
        rd_chk(8'hF8, 8'h55, OKAY);
        xfer(1'b0, 8'hF4, 8'h00);
        if (rd[1] !== 1'b0 || irq_out !== 1'b0) begin
            $display("ERROR: RX_VALID / irq still 1 after the RXDATA read"); errors = errors + 1;
        end

        // 5. holes in the map -> DECERR from the default slave
        if (bus_err !== 1'b1) begin $display("ERROR: bus_err should be 1 after the SLVERR tests"); errors = errors + 1; end
        rd_chk(8'h20, 8'h00, DECERR);
        lat_err = lat;
        rd_chk(8'h7F, 8'h00, DECERR);
        rd_chk(8'h80, 8'h00, DECERR);
        rd_chk(8'hBF, 8'h00, DECERR);
        wr(8'hB0, 8'hFF, DECERR);
        for (i = 0; i < 16; i = i + 1) rd_chk(i, 8'hA0 ^ (i * 8'd17), OKAY);   // RAM untouched

        // 7. Rev 2: SYSCTL. Captured: the first error of the test (write to
        //    GPIO IN, SLVERR), OVF from the 6 errors after it.
        rd_chk(8'hD8, 8'hD2, OKAY);                  // VALID OVF, write, CPU, SLVERR
        rd_chk(8'hDC, 8'hE4, OKAY);                  // ERR_ADDR
        rd_chk(8'hD4, 8'h03, OKAY);                  // IRQ_EN reset value, no slave isolated
        wr(8'hD8, 8'h80, OKAY);                      // W1C
        rd_chk(8'hD8, 8'h00, OKAY);
        wr(8'hD0, 8'h00, SLVERR);                    // IRQ_STAT is read only
        wr(8'hDC, 8'h00, SLVERR);                    // ERR_ADDR is read only
        rd_chk(8'hD8, 8'hD2, OKAY);                  // first of the 2: write, CPU, SLVERR, OVF
        rd_chk(8'hDC, 8'hD0, OKAY);
        wr(8'hD8, 8'h80, OKAY);
        //    interrupt mask: UART RX_VALID pending, UART enable off -> irq_out = 0
        wr(8'hF0, 8'hA5, OKAY);
        rd = 8'h00;
        while (rd[1] !== 1'b1) xfer(1'b0, 8'hF4, 8'h00);
        rd_chk(8'hD0, 8'h22, OKAY);                  // source UART, pending UART
        if (irq_out !== 1'b1) begin $display("ERROR: irq_out = 0, UART enabled"); errors = errors + 1; end
        wr(8'hD4, 8'h01, OKAY);                      // Timer/ADC only
        rd_chk(8'hD0, 8'h02, OKAY);                  // source UART, nothing pending
        if (irq_out !== 1'b0) begin $display("ERROR: irq_out = 1, UART masked"); errors = errors + 1; end
        rd_chk(8'hF8, 8'hA5, OKAY);                  // clears RX_VALID
        wr(8'hD4, 8'h0B, OKAY);                      // Timer/ADC, UART, DMA

        // 8. Rev 2: DMA. RAM 0..7 -> RAM 8..15
        wr(8'hC0, 8'h00, OKAY);                      // SRC
        wr(8'hC4, 8'h08, OKAY);                      // DST
        wr(8'hC8, 8'h08, OKAY);                      // LEN
        wr(8'hCC, 8'h0F, OKAY);                      // START, SRC_INC, DST_INC, IRQ_EN
        wr(8'hC0, 8'h55, SLVERR);                    // busy: refused
        wr(8'hD8, 8'h80, OKAY);                      // clear that capture
        rd = 8'h01;
        while (rd[0] !== 1'b0) xfer(1'b0, 8'hCC, 8'h00);   // the CPU polls BUSY
        rd_chk(8'hCC, 8'h1E, OKAY);                  // DONE, IRQ_EN, DST_INC, SRC_INC
        if (irq_out !== 1'b1) begin $display("ERROR: no DMA done interrupt"); errors = errors + 1; end
        rd_chk(8'hD0, 8'h88, OKAY);                  // DMA source and pending
        for (i = 0; i < 8; i = i + 1) rd_chk(8 + i, 8'hA0 ^ (i * 8'd17), OKAY);
        rd_chk(8'hC8, 8'h00, OKAY);                  // LEN counted down
        wr(8'hCC, 8'h10, OKAY);                      // CLEAR
        if (irq_out !== 1'b0) begin $display("ERROR: DMA interrupt not cleared"); errors = errors + 1; end
        //    RAM 0..3 -> GPIO OUT (fixed destination): gpio_out ends with byte 3
        wr(8'hC0, 8'h00, OKAY);
        wr(8'hC4, 8'hE0, OKAY);
        wr(8'hC8, 8'h04, OKAY);
        wr(8'hCC, 8'h03, OKAY);                      // START, SRC_INC
        rd = 8'h01;
        while (rd[0] !== 1'b0) xfer(1'b0, 8'hCC, 8'h00);
        if (gpio_out !== (8'hA0 ^ (3 * 8'd17))) begin
            $display("ERROR: DMA to GPIO: gpio_out = 0x%02h", gpio_out); errors = errors + 1;
        end
        //    source in a hole: DECERR stops the DMA, capture shows MASTER = DMA
        wr(8'hC0, 8'h80, OKAY);
        wr(8'hC4, 8'h00, OKAY);
        wr(8'hC8, 8'h04, OKAY);
        wr(8'hCC, 8'h03, OKAY);
        rd = 8'h01;
        while (rd[0] !== 1'b0) xfer(1'b0, 8'hCC, 8'h00);
        rd_chk(8'hCC, 8'h32, OKAY);                  // ERR, DONE, SRC_INC
        rd_chk(8'hC8, 8'h04, OKAY);                  // nothing copied
        rd_chk(8'hD8, 8'h8B, OKAY);                  // VALID, read, DMA, DECERR
        rd_chk(8'hDC, 8'h80, OKAY);
        rd_chk(8'h00, 8'hA0, OKAY);                  // RAM 0 untouched
        wr(8'hCC, 8'h10, OKAY);
        wr(8'hD8, 8'h80, OKAY);

        // 6. report
        $display("Latency (clocks from req to done): RAM w %0d r %0d | TADC w %0d r %0d | GPIO w %0d r %0d | UART w %0d r %0d | DECERR %0d",
                 lat_ram_w, lat_ram_r, lat_tadc_w, lat_tadc_r, lat_apb_w, lat_apb_r, lat_uart_w, lat_uart_r, lat_err);
        chk_m.report; chk_d.report; chk_f.report; chk_apb.report;
        errors = errors + chk_m.errors + chk_d.errors + chk_f.errors + chk_apb.errors;
        if (chk_m.n_decerr != 5 || chk_m.n_slverr != 5 || chk_apb.n_slverr != 5 || chk_d.n_decerr != 1) begin
            $display("ERROR: response counts DECERR %0d SLVERR %0d PSLVERR %0d DMA DECERR %0d (expected 5, 5, 5, 1)",
                     chk_m.n_decerr, chk_m.n_slverr, chk_apb.n_slverr, chk_d.n_decerr);
            errors = errors + 1;
        end
        if (errors == 0) $display("PASS: tb_bus, AXI4-Lite + APB fabric (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end

    initial begin #2000000; $display("ERROR: timeout"); $finish; end
endmodule
