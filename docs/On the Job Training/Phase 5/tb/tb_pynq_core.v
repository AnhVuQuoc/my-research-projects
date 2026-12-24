// =============================================================================
// File        : tb_pynq_core.v
// Module      : tb_pynq_core
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Testbench of the PYNQ-Z2 block (fpga/p5_pynq_core.v) seen from
//               the ARM: an AXI4-Lite master BFM does what the Python driver
//               (python/p5_soc.py) does on the board, register by register.
//   1  ID register, the SoC boots from firmware.mem: "P5 OK!" in the RX FIFO
//   2  VIN0 default 1241 (1.000 V) -> "A0=077";  VIN0 = 3103 -> "A0=193"
//   3  host UART byte 0x80 -> PWM 50 %: PWM_HIGH = 32768 +- 64
//   4  GPIO override SW = 2 -> loopback ch2 (RC filter of pwm_out) -> ~128
//   5  GPIO override BTN0 -> DECERR -> STATUS.bus_err = 1, BUSERR counter > 0
//   6  performance counters: CYCLES, RETIRED, SLEEP, IRQS > 0
//   7  loader: RUN = 0, led_count.mem written to the program RAM, read back,
//      RUN = 1, gpio_out (STATUS[15:8]) counts
//   8  rev 2: IMEM write while the SoC runs -> BRESP SLVERR, word unchanged;
//      byte-enable write of VIN0 changes one byte only; BTN3 (debounced) resets
//      the SoC (new boot line), a 1-clock glitch on BTN3 does not
//   CLKS_PER_BIT = 16 for speed (868 on the board).
// =============================================================================
`timescale 1ns / 1ps

module tb_pynq_core;
    reg         clk = 1'b0, aresetn = 1'b0;
    always #5 clk = ~clk;

    reg  [11:0] awaddr = 0, araddr = 0;
    reg  [31:0] wdata = 0;
    reg  [3:0]  wstrb = 4'hF;
    reg         awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;
    reg  [1:0]  sw = 2'b00;
    reg  [3:0]  btn = 4'b0000;
    wire [3:0]  led;
    wire        led4_r, led4_g, led4_b, led5_r, led5_g, led5_b;
    wire        ja_uart_tx, ja_pwm, ja_sample;

    p5_pynq_core #(.CLKS_PER_BIT(16), .MEM_FILE("../fpga/firmware.mem"), .DB_BITS(4)) dut (
        .aclk (clk), .aresetn (aresetn),
        .s_axi_awaddr (awaddr), .s_axi_awprot (3'b000), .s_axi_awvalid (awvalid), .s_axi_awready (awready),
        .s_axi_wdata (wdata), .s_axi_wstrb (wstrb), .s_axi_wvalid (wvalid), .s_axi_wready (wready),
        .s_axi_bresp (bresp), .s_axi_bvalid (bvalid), .s_axi_bready (bready),
        .s_axi_araddr (araddr), .s_axi_arprot (3'b000), .s_axi_arvalid (arvalid), .s_axi_arready (arready),
        .s_axi_rdata (rdata), .s_axi_rresp (rresp), .s_axi_rvalid (rvalid), .s_axi_rready (rready),
        .sw (sw), .btn (btn), .led (led),
        .led4_r (led4_r), .led4_g (led4_g), .led4_b (led4_b),
        .led5_r (led5_r), .led5_g (led5_g), .led5_b (led5_b),
        .ja_uart_tx (ja_uart_tx), .ja_uart_rx (1'b1), .ja_pwm (ja_pwm), .ja_sample (ja_sample));

    axil_checker #(.NAME("AXI host")) chk (
        .clk (clk), .rst_n (aresetn),
        .awaddr ({20'h0, awaddr}), .awvalid (awvalid), .awready (awready),
        .wdata (wdata), .wstrb (wstrb), .wvalid (wvalid), .wready (wready),
        .bresp (bresp), .bvalid (bvalid), .bready (bready),
        .araddr ({20'h0, araddr}), .arvalid (arvalid), .arready (arready),
        .rdata (rdata), .rresp (rresp), .rvalid (rvalid), .rready (rready));

    // ---------------- AXI4-Lite master BFM (what pynq.MMIO does) ----------------
    reg [1:0] last_bresp;
    task axi_write(input [11:0] a, input [31:0] d);
        begin
            @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1; bready = 1;
            @(posedge clk); while (!(awready && wready)) @(posedge clk);
            @(negedge clk); awvalid = 0; wvalid = 0;
            while (!bvalid) @(posedge clk);
            last_bresp = bresp;
            @(posedge clk); @(negedge clk); bready = 0; wstrb = 4'hF;
        end
    endtask

    reg [31:0] rd;
    task axi_read(input [11:0] a);
        begin
            @(negedge clk); araddr = a; arvalid = 1; rready = 1;
            @(posedge clk); while (!arready) @(posedge clk);
            @(negedge clk); arvalid = 0;
            while (!rvalid) @(posedge clk);
            rd = rdata;
            @(posedge clk); @(negedge clk); rready = 0;
        end
    endtask

    // ---------------- host side UART: read lines from the RX FIFO ----------------
    integer        errors = 0, n_lines = 0;
    reg [8*16-1:0] line_buf = 0, last_line = 0;
    task read_line(input integer max_polls);
        integer p; reg got;
        begin
            got = 0; p = 0;
            while (!got && p < max_polls) begin
                axi_read(12'h028);
                if (rd[8]) begin
                    if (rd[7:0] == 8'h0A) begin
                        last_line = line_buf; line_buf = 0; got = 1; n_lines = n_lines + 1;
                        $display("[%0t] host read line: \"%0s\"", $time, last_line);
                    end else if (rd[7:0] != 8'h0D) line_buf = {line_buf[8*15-1:0], rd[7:0]};
                end else begin
                    repeat (20) @(posedge clk); p = p + 1;
                end
            end
            if (!got) begin $display("ERROR: no line"); errors = errors + 1; end
        end
    endtask

    task expect_line(input [8*16-1:0] e);
        if (last_line !== e) begin
            $display("ERROR: line \"%0s\", expected \"%0s\"", last_line, e); errors = errors + 1;
        end
    endtask

    function integer code_of(input [8*16-1:0] l);
        code_of = (l[23:16] - 8'h30) * 100 + (l[15:8] - 8'h30) * 10 + (l[7:0] - 8'h30);
    endfunction

    reg  [15:0] prog [0:255];
    integer     i, c;
    initial begin
        $dumpfile("tb_pynq_core.vcd");
        $dumpvars(0, tb_pynq_core);
        repeat (5) @(posedge clk);
        aresetn = 1'b1;

        // 1. ID and boot line
        axi_read(12'h000);
        if (rd !== 32'h5035_0001) begin $display("ERROR: ID = %h", rd); errors = errors + 1; end
        else $display("[%0t] ID = 0x%08h", $time, rd);
        read_line(2000);
        expect_line("P5 OK!");

        // 2. ADC through the emulator
        read_line(2000);
        expect_line("A0=077");
        axi_write(12'h010, 32'd3103);              // VIN0 = 2.500 V
        read_line(2000);
        expect_line("A0=193");

        // 3. host UART -> SoC: PWM 50 %
        axi_write(12'h024, 32'h80);
        repeat (140000) @(posedge clk);            // two meter windows
        axi_read(12'h030);
        $display("[%0t] PWM_HIGH = %0d of 65536 (duty %0d %%)", $time, rd, rd * 100 / 65536);
        if (rd < 32768 - 64 || rd > 32768 + 64) begin $display("ERROR: PWM_HIGH"); errors = errors + 1; end

        // 4. loopback ch2 with the GPIO override (as the switches would do)
        axi_write(12'h00C, 32'h02);                // GPIO_HOST = SW1
        axi_write(12'h004, 32'h05);                // RUN + GPIO_OVR
        repeat (110000) @(posedge clk);            // about 6.7 tau
        drain_lines;
        c = code_of(last_line);
        if (last_line[39:32] !== "2" || c < 124 || c > 132) begin
            $display("ERROR: loopback line \"%0s\", expected A2=128 +- 4", last_line); errors = errors + 1;
        end else
            $display("[%0t] loopback ok: \"%0s\"", $time, last_line);
        axi_read(12'h020);
        $display("[%0t] VIN2 (filtered PWM) = %0d of 4096", $time, rd[11:0]);

        // 5. BTN0 through the override -> DECERR
        axi_write(12'h00C, 32'h12);
        repeat (5000) @(posedge clk);
        axi_write(12'h00C, 32'h00);
        axi_read(12'h008);
        if (rd[1] !== 1'b1) begin $display("ERROR: bus_err = 0 after BTN0"); errors = errors + 1; end
        axi_read(12'h050);
        $display("[%0t] STATUS.bus_err = 1, BUSERR counter = %0d", $time, rd);
        if (rd == 0) begin $display("ERROR: BUSERR counter = 0"); errors = errors + 1; end

        // 6. performance counters
        axi_read(12'h034); c = rd;
        axi_read(12'h038);
        $display("[%0t] CYCLES %0d RETIRED %0d", $time, c, rd);
        if (c == 0 || rd == 0) begin $display("ERROR: counters"); errors = errors + 1; end
        axi_read(12'h048); $display("            SLEEP %0d (%0d %%)", rd, rd * 100 / c);
        axi_read(12'h04C); $display("            IRQS  %0d", rd);
        if (rd == 0) begin $display("ERROR: IRQS = 0"); errors = errors + 1; end

        // 7. loader: write led_count.mem, read back, run
        $readmemh("../fpga/led_count.mem", prog);
        axi_write(12'h004, 32'h00);                // RUN = 0: SoC in reset
        for (i = 0; i < 256; i = i + 1) axi_write(12'h400 + 4 * i, {16'h0, prog[i]});
        for (i = 0; i < 256; i = i + 1) begin
            axi_read(12'h400 + 4 * i);
            if (rd[15:0] !== prog[i]) begin
                $display("ERROR: IMEM[%0d] = %h, expected %h", i, rd[15:0], prog[i]); errors = errors + 1;
            end
        end
        axi_write(12'h004, 32'h09);                // RUN + PERF_CLR
        repeat (20000) @(posedge clk);
        axi_read(12'h008); c = rd[15:8];
        repeat (20000) @(posedge clk);
        axi_read(12'h008);
        $display("[%0t] led_count: gpio_out %0d -> %0d, bus_err %b after reload", $time, c, rd[15:8], rd[1]);
        if (rd[15:8] == c || rd[15:8] == 0) begin $display("ERROR: gpio_out does not count"); errors = errors + 1; end
        if (rd[1] !== 1'b0) begin $display("ERROR: bus_err not cleared by the SoC reset"); errors = errors + 1; end

        // 8. rev 2 checks
        axi_read(12'h400); c = rd;
        axi_write(12'h400, 32'h0000F000);              // SoC is running: must be refused
        axi_read(12'h400);
        if (last_bresp !== 2'b10 || rd !== c) begin
            $display("ERROR: IMEM write while running: BRESP %b, word %h (was %h)", last_bresp, rd, c); errors = errors + 1;
        end else $display("[%0t] IMEM write while running refused with SLVERR, word kept", $time);
        axi_write(12'h010, 32'h00000FFF);              // VIN0 = 0xFFF
        @(negedge clk); wstrb = 4'b0001;
        axi_write(12'h010, 32'h00000A55);              // only byte 0 -> 0xF55
        axi_read(12'h010);
        if (rd[11:0] !== 12'hF55) begin $display("ERROR: byte-enable write VIN0 = %h", rd[11:0]); errors = errors + 1; end
        else $display("[%0t] WSTRB = 0001 on VIN0: 0xFFF -> 0x%h (byte 1 kept)", $time, rd[11:0]);
        axi_read(12'h034); c = rd;
        @(negedge clk); btn[3] = 1'b1; @(negedge clk); btn[3] = 1'b0;           // 1-clock glitch
        repeat (200) @(posedge clk);
        axi_read(12'h034);
        if (rd <= c) begin $display("ERROR: a 1-clock BTN3 glitch reset the SoC"); errors = errors + 1; end
        btn[3] = 1'b1; repeat (100) @(posedge clk); btn[3] = 1'b0;               // a real press
        axi_write(12'h004, 32'h00);                    // load the main firmware back while in reset
        $readmemh("../fpga/firmware.mem", prog);
        for (i = 0; i < 256; i = i + 1) axi_write(12'h400 + 4 * i, {16'h0, prog[i]});
        axi_write(12'h004, 32'h09);
        drain_lines; line_buf = 0;
        btn[3] = 1'b1; repeat (100) @(posedge clk); btn[3] = 1'b0;               // press BTN3: reboot
        read_line(4000);
        if (last_line !== "P5 OK!") begin $display("ERROR: BTN3 did not reboot the SoC"); errors = errors + 1; end
        else $display("[%0t] BTN3 (debounced) rebooted the SoC: \"%0s\"", $time, last_line);

        chk.report;
        errors = errors + chk.errors;
        if (errors == 0) $display("PASS: tb_pynq_core, PYNQ-Z2 block seen from the ARM (Vu Quoc Anh, SE203519)");
        else             $display("TEST FAILED: %0d errors", errors);
        $finish;
    end

    task drain_lines;                              // read until the RX FIFO stays empty
        integer quiet;
        begin
            quiet = 0;
            while (quiet < 3) begin
                axi_read(12'h02C);
                if (rd[25:16] != 0) begin read_line(2000); quiet = 0; end
                else begin repeat (2000) @(posedge clk); quiet = quiet + 1; end
            end
        end
    endtask

    initial begin #20_000_000; $display("ERROR: timeout"); $finish; end
endmodule
