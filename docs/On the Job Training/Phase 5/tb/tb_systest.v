// =============================================================================
// File        : tb_systest.v
// Module      : tb_systest
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Rev 2 system test: the CPU runs programs/p5_systest.asm (DMA
//               copy with a WFI wait, DMA done and bus error interrupts through
//               the interrupt controller, error capture) on risc8_soc, with a
//               program RAM loaded from sim/systest.mem.
//   Checks : gpio_out = 0xA5 and halted = 1 at the end (the firmware checks
//            the data itself and writes 0xE3..0xE5 on a failure), the clock
//            gate stopped the CPU clock while it slept in WFI and stops it for
//            good after HLT, the DMA really moved the bytes over its own AXI
//            port, 0 protocol errors on the CPU, DMA and fabric AXI ports and
//            on APB.
//   Run    : python3 scripts/asm8.py programs/p5_systest.asm sim/systest.mem
//            iverilog -g2005 -Isrc -o sim/systest.out tb/tb_systest.v \
//                     tb/amba_checker.v <src without prog_rom.v, risc8_soc_top.v>
// =============================================================================
`timescale 1ns / 1ps

module tb_systest;
    reg clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    reg  [15:0] rom [0:255];
    wire [7:0]  imem_addr, gpio_out, adc_dac;
    wire        uart_tx, pwm_out, adc_sample, irq_out, bus_err, halted;
    wire [1:0]  adc_ch;
    wire        d_retire, d_freeze, d_stall, d_flush, d_sleep;
    initial $readmemh("systest.mem", rom);
`ifdef AXI_VCD
    // Rev 2: full dump for the AXI view of DMA + arbiter + errors (make axi_waves)
    initial begin
        $dumpfile("tb_systest.vcd");
        $dumpvars(0, tb_systest);
    end
`endif

    risc8_soc #(.CLKS_PER_BIT(16)) dut (
        .clk (clk), .rst_n (rst_n),
        .imem_addr (imem_addr), .imem_data (rom[imem_addr]),
        .uart_rx (uart_tx), .uart_tx (uart_tx),
        .gpio_out (gpio_out), .gpio_in (8'h00), .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (1'b0),
        .irq_out (irq_out), .bus_err (bus_err), .halted (halted),
        .dbg_retire (d_retire), .dbg_freeze (d_freeze), .dbg_stall (d_stall),
        .dbg_flush (d_flush), .dbg_sleep (d_sleep));

    axil_checker #(.NAME("SYS cpu")) chk_m (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.awaddr), .awvalid (dut.awvalid), .awready (dut.awready),
        .wdata (dut.wdata), .wstrb (dut.wstrb), .wvalid (dut.wvalid), .wready (dut.wready),
        .bresp (dut.bresp), .bvalid (dut.bvalid), .bready (dut.bready),
        .araddr (dut.araddr), .arvalid (dut.arvalid), .arready (dut.arready),
        .rdata (dut.rdata), .rresp (dut.rresp), .rvalid (dut.rvalid), .rready (dut.rready));
    axil_checker #(.NAME("SYS dma")) chk_d (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.dm_awaddr), .awvalid (dut.dm_awvalid), .awready (dut.dm_awready),
        .wdata (dut.dm_wdata), .wstrb (dut.dm_wstrb), .wvalid (dut.dm_wvalid), .wready (dut.dm_wready),
        .bresp (dut.dm_bresp), .bvalid (dut.dm_bvalid), .bready (dut.dm_bready),
        .araddr (dut.dm_araddr), .arvalid (dut.dm_arvalid), .arready (dut.dm_arready),
        .rdata (dut.dm_rdata), .rresp (dut.dm_rresp), .rvalid (dut.dm_rvalid), .rready (dut.dm_rready));
    axil_checker #(.NAME("SYS fab")) chk_f (
        .clk (clk), .rst_n (rst_n),
        .awaddr (dut.f_awaddr), .awvalid (dut.f_awvalid), .awready (dut.f_awready),
        .wdata (dut.f_wdata), .wstrb (dut.f_wstrb), .wvalid (dut.f_wvalid), .wready (dut.f_wready),
        .bresp (dut.f_bresp), .bvalid (dut.f_bvalid), .bready (dut.f_bready),
        .araddr (dut.f_araddr), .arvalid (dut.f_arvalid), .arready (dut.f_arready),
        .rdata (dut.f_rdata), .rresp (dut.f_rresp), .rvalid (dut.f_rvalid), .rready (dut.f_rready));
    apb_checker #(.NAME("SYS APB"), .NS(4)) chk_apb (
        .clk (clk), .rst_n (rst_n),
        .psel_vec ({dut.psel_dma, dut.psel_sys, dut.psel_gpio, dut.psel_uart}), .pstrb (dut.pstrb),
        .psel (dut.psel_uart | dut.psel_gpio | dut.psel_sys | dut.psel_dma), .penable (dut.penable),
        .pwrite (dut.pwrite), .paddr (dut.paddr), .pwdata (dut.pwdata),
        .pready (dut.u_bridge.pready), .pslverr (dut.u_bridge.pslverr));

    // ---------------- clock gate and DMA statistics ----------------
    integer n_clk = 0, n_gclk = 0, n_sleep = 0, n_gated = 0, n_dma_w = 0, n_dma_r = 0;
    always @(posedge clk) if (rst_n) begin
        n_clk = n_clk + 1;
        if (d_sleep) n_sleep = n_sleep + 1;
        if (!dut.u_cg.en_lat) n_gated = n_gated + 1;      // latch closed: no CPU edge
        if (dut.dm_bvalid && dut.dm_bready) n_dma_w = n_dma_w + 1;
        if (dut.dm_rvalid && dut.dm_rready) n_dma_r = n_dma_r + 1;
    end
    always @(posedge dut.cpu_clk) if (rst_n) n_gclk = n_gclk + 1;

    integer errors = 0, g_at_halt;
    initial begin
        repeat (5) @(posedge clk); rst_n = 1'b1;
        wait (halted === 1'b1);
        repeat (20) @(posedge clk);
        g_at_halt = n_gclk;
        repeat (200) @(posedge clk);
        $display("gpio_out = 0x%02h (0xA5 = pass), halted = %b", gpio_out, halted);
        $display("Clock: %0d clocks, %0d CPU clock edges, %0d gated (%0d asleep in WFI)",
                 n_clk, n_gclk, n_gated, n_sleep);
        $display("DMA: %0d reads and %0d writes over its own AXI port", n_dma_r, n_dma_w);
        chk_m.report; chk_d.report; chk_f.report; chk_apb.report;
        if (gpio_out !== 8'hA5) begin $display("ERROR: firmware reports failure 0x%02h", gpio_out); errors = errors + 1; end
        if (n_gated == 0) begin $display("ERROR: the CPU clock was never gated"); errors = errors + 1; end
        if (n_gclk != g_at_halt) begin $display("ERROR: CPU clock still running after HLT"); errors = errors + 1; end
        if (n_dma_r != 4 || n_dma_w != 4) begin $display("ERROR: DMA transfers %0d / %0d", n_dma_r, n_dma_w); errors = errors + 1; end
        if (chk_d.n_decerr != 0 || chk_m.n_decerr != 1) begin $display("ERROR: DECERR count"); errors = errors + 1; end
        errors = errors + chk_m.errors + chk_d.errors + chk_f.errors + chk_apb.errors;
        if (errors == 0) $display("PASS: tb_systest, Rev 2 DMA + interrupts + clock gate (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end
    initial begin #200000; $display("ERROR: timeout (gpio_out 0x%02h)", gpio_out); $finish; end
endmodule
