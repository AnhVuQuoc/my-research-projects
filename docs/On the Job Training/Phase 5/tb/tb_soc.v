// =============================================================================
// File        : tb_soc.v
// Module      : tb_soc
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Self-checking testbench of the whole chip (risc8_soc_top with
//               the firmware programs/p5_main.asm in its ROM). Same plan as the
//               course tb (Part I), adapted to our chip and extended.
//   Analog front end model (real numbers, VREF = 3.3 V):
//     4 inputs: vin0, vin1 set by the test, vin2 = pwm_out through an RC
//     low-pass filter (tau = 16384 clocks, loopback PWM -> ADC), vin3 = 0 V.
//     Sample and hold follows vin[adc_ch] while adc_sample = 1, the DAC gives
//     adc_dac / 256 x VREF, the comparator answers 3 ns late (asynchronous
//     to the clock: the CMP_SYNC synchronizer is really used).
//   Checks:
//     1  boot line "P5 OK!" (CPU -> AXI -> bridge -> APB -> UART -> pin)
//     2  vin0 = 1.000 V -> line "A0=077", gpio_out = 77 (ADC, ISR, mailbox)
//     3  pwm_out 256 clocks high, 768 low (timer set up over AXI4-Lite)
//     4  vin0 = 2.500 V -> "A0=193", gpio_out = 193
//     5  vin0 = 2.510 V -> code 194: gpio_out follows, but no new line
//        (report on change with a dead band of 1 LSB)
//     6  SW0 = 1 (gpio_in[0]) -> channel 1, vin1 = 0.5 V -> "A1=038"
//     7  byte 0x80 into uart_rx -> PWM 512 / 512 clocks (UART RX interrupt)
//     8  loopback: SW1 = 1 -> channel 2 = filtered PWM: code ~ 128, then
//        byte 0xC0 -> code ~ 192 (within 4 LSB: ripple, sampled at a fixed
//        PWM phase)
//     9  BTN0 -> read of 0x80 -> DECERR; BTN1 -> write to GPIO IN -> SLVERR;
//        bus_err = 1, and the checkers counted both kinds of answer
//    10  0 protocol errors on 5 AXI4-Lite interfaces and on APB, no HLT
//   RTL : iverilog -g2005 -o sim/soc.out tb/tb_soc.v tb/amba_checker.v src/*.v
//   Gate: -DGATE_LEVEL with the netlist: real 868 clocks per bit, checks 1 to 5
//         and 7 (no internal signals in a netlist, so no checkers).
//   Experiment switches (Part K): -DNO_FORWARDING, -DAPB_WAIT, -DAXI_WAIT.
//   -DNO_VCD: no waveform file.
//   Rev 2, SDF gate level (scripts/run_gls_sdf.sh): -DGATE_LEVEL -DGLS_PS
//   -DSDF_FILE=\"<file>\": ps time unit (Icarus reads SDF numbers in the
//   time unit of the design, so everything runs in ps) and $sdf_annotate.
//   Experiment 4: -DEXP_LOAD -DCPB_REAL (real 115200 baud): no checks, the
//   input changes every 200,000 clocks for 2,000,000 clocks, then the report
//   shows how long the CPU slept (compare p5_main with p5_polltx).
// =============================================================================
`ifdef GLS_PS
`timescale 1ps / 1ps
`else
`timescale 1ns / 1ps
`endif

module tb_soc;

`ifdef GATE_LEVEL
  `define TB_REAL_CPB
`endif
`ifdef CPB_REAL
  `define TB_REAL_CPB
`endif
`ifdef TB_REAL_CPB
    localparam CPB = 868;                       // the netlist has the default
`else
    localparam CPB = 16;                        // short bit time for RTL
`endif
`ifdef GLS_PS
    localparam real NS         = 1000.0;        // Rev 2: time unit is 1 ps
`else
    localparam real NS         = 1.0;
`endif
`ifdef CLK_NS
    localparam real CLK_PERIOD = `CLK_NS * NS;  // Rev 2: other clock (SDF GLS at ss)
`else
    localparam real CLK_PERIOD = 10.0 * NS;     // 100 MHz
`endif
    localparam real BIT_TIME   = CPB * CLK_PERIOD;
    localparam real VREF       = 3.3;
    localparam real TAU        = 16384.0;       // RC filter, in clocks

    reg        clk = 1'b0, rst_n = 1'b0;
    reg        uart_rx = 1'b1;
    reg  [7:0] gpio_in = 8'h00;
    wire       uart_tx, pwm_out, adc_sample, irq_out, bus_err, halted;
    wire [7:0] gpio_out, adc_dac;
    wire [1:0] adc_ch;
    wire       adc_cmp;

    always #(CLK_PERIOD / 2.0) clk = ~clk;

    // ---------------- device under test ----------------
`ifdef SDF_FILE
    initial $sdf_annotate(`SDF_FILE, dut);      // Rev 2: post-layout delays
`endif
`ifdef POWER_VCD
    // Rev 2: switching activity of the netlist in a time window, for power
    // analysis with OpenSTA read_vcd (scripts/run_power_vcd.sh)
    initial begin
        #(`PV_T0_US * 1000.0 * NS);
        $dumpfile(`POWER_VCD);
        $dumpvars(0, dut);
        #((`PV_T1_US - `PV_T0_US) * 1000.0 * NS);
        $dumpoff;
    end
`endif
`ifdef AXI_VCD
    // Rev 2: whole run, bus level only (make axi_waves). Every AXI4-Lite and
    // APB wire of risc8_soc plus the internals of arbiter, interconnect,
    // bridge, DMA and sysctl. Compile with -DNO_VCD so the full dump is off.
    initial begin
        $dumpfile("tb_soc_axi.vcd");
        $dumpvars(1, tb_soc.dut.u_soc);
        $dumpvars(1, tb_soc.dut.u_soc.u_arb);
        $dumpvars(1, tb_soc.dut.u_soc.u_xbar);
        $dumpvars(1, tb_soc.dut.u_soc.u_bridge);
        $dumpvars(1, tb_soc.dut.u_soc.u_dma);
        $dumpvars(1, tb_soc.dut.u_soc.u_sys);
        $dumpvars(1, tb_soc.dut.u_soc.u_cpu.pc_out, tb_soc.dut.u_soc.u_cpu.freeze, tb_soc.dut.u_soc.u_cpu.irq_take);
        $dumpvars(1, tb_soc.uart_tx, tb_soc.gpio_in, tb_soc.gpio_out);
`ifdef AXI_VCD_T0_US
        // optional window (long runs such as Experiment 4): record only
        // from AXI_VCD_T0_US to AXI_VCD_T1_US microseconds
        $dumpoff;
        #(`AXI_VCD_T0_US * 1000.0);
        $dumpon;
`ifdef AXI_VCD_T1_US
        #((`AXI_VCD_T1_US - `AXI_VCD_T0_US) * 1000.0);
        $dumpoff;
`endif
`endif
    end
`endif
`ifdef GATE_LEVEL
    risc8_soc_top dut (
`else
    risc8_soc_top #(.CLKS_PER_BIT(CPB)) dut (
`endif
        .clk (clk), .rst_n (rst_n),
        .uart_rx (uart_rx), .uart_tx (uart_tx),
        .gpio_out (gpio_out), .gpio_in (gpio_in),
        .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (adc_cmp),
        .irq_out (irq_out), .bus_err (bus_err), .halted (halted)
    );

    // ---------------- analog front end model ----------------
    real vin0 = 1.000, vin1 = 0.500, vrc = 0.0, vin3 = 0.0;
    real vsel, vhold = 0.0, vdac;
    reg  cmp_q = 1'b0;
    always @(posedge clk) vrc = vrc + ((pwm_out === 1'b1 ? VREF : 0.0) - vrc) / TAU;   // RC filter
    always @(*) begin
        case (adc_ch)
            2'd0: vsel = vin0;
            2'd1: vsel = vin1;
            2'd2: vsel = vrc;
            default: vsel = vin3;
        endcase
    end
    always @(posedge clk) if (adc_sample === 1'b1) vhold <= vsel;           // sample and hold
    always @(*) vdac = adc_dac * VREF / 256.0;                              // ideal 8-bit DAC
    always @(*) cmp_q <= #(3.0 * NS) (vhold >= vdac);                       // comparator, 3 ns late
    assign adc_cmp = cmp_q;

    function integer code_of(input real v);                                 // what an ideal ADC gives
        integer c;
        begin
            c = $rtoi(v * 256.0 / VREF);
            code_of = (c > 255) ? 255 : ((c < 0) ? 0 : c);
        end
    endfunction

`ifndef GATE_LEVEL
    // ---------------- protocol checkers: CPU port, 3 slave ports, APB ----------------
    axil_checker #(.NAME("AXI m")) chk_m (
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .awaddr (dut.u_soc.awaddr), .awvalid (dut.u_soc.awvalid), .awready (dut.u_soc.awready),
        .wdata (dut.u_soc.wdata), .wstrb (dut.u_soc.wstrb), .wvalid (dut.u_soc.wvalid), .wready (dut.u_soc.wready),
        .bresp (dut.u_soc.bresp), .bvalid (dut.u_soc.bvalid), .bready (dut.u_soc.bready),
        .araddr (dut.u_soc.araddr), .arvalid (dut.u_soc.arvalid), .arready (dut.u_soc.arready),
        .rdata (dut.u_soc.rdata), .rresp (dut.u_soc.rresp), .rvalid (dut.u_soc.rvalid), .rready (dut.u_soc.rready));
    axil_checker #(.NAME("AXI ram")) chk_s0 (
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .awaddr (dut.u_soc.x_awaddr), .awvalid (dut.u_soc.x_awvalid[0]), .awready (dut.u_soc.x_awready[0]),
        .wdata (dut.u_soc.x_wdata), .wstrb (dut.u_soc.x_wstrb), .wvalid (dut.u_soc.x_wvalid[0]), .wready (dut.u_soc.x_wready[0]),
        .bresp (dut.u_soc.bresp0), .bvalid (dut.u_soc.x_bvalid[0]), .bready (dut.u_soc.x_bready[0]),
        .araddr (dut.u_soc.x_araddr), .arvalid (dut.u_soc.x_arvalid[0]), .arready (dut.u_soc.x_arready[0]),
        .rdata (dut.u_soc.rdata0), .rresp (dut.u_soc.rresp0), .rvalid (dut.u_soc.x_rvalid[0]), .rready (dut.u_soc.x_rready[0]));
    axil_checker #(.NAME("AXI tadc")) chk_s1 (
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .awaddr (dut.u_soc.x_awaddr), .awvalid (dut.u_soc.x_awvalid[1]), .awready (dut.u_soc.x_awready[1]),
        .wdata (dut.u_soc.x_wdata), .wstrb (dut.u_soc.x_wstrb), .wvalid (dut.u_soc.x_wvalid[1]), .wready (dut.u_soc.x_wready[1]),
        .bresp (dut.u_soc.bresp1), .bvalid (dut.u_soc.x_bvalid[1]), .bready (dut.u_soc.x_bready[1]),
        .araddr (dut.u_soc.x_araddr), .arvalid (dut.u_soc.x_arvalid[1]), .arready (dut.u_soc.x_arready[1]),
        .rdata (dut.u_soc.rdata1), .rresp (dut.u_soc.rresp1), .rvalid (dut.u_soc.x_rvalid[1]), .rready (dut.u_soc.x_rready[1]));
    axil_checker #(.NAME("AXI apb")) chk_s2 (
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .awaddr (dut.u_soc.x_awaddr), .awvalid (dut.u_soc.x_awvalid[2]), .awready (dut.u_soc.x_awready[2]),
        .wdata (dut.u_soc.x_wdata), .wstrb (dut.u_soc.x_wstrb), .wvalid (dut.u_soc.x_wvalid[2]), .wready (dut.u_soc.x_wready[2]),
        .bresp (dut.u_soc.bresp2), .bvalid (dut.u_soc.x_bvalid[2]), .bready (dut.u_soc.x_bready[2]),
        .araddr (dut.u_soc.x_araddr), .arvalid (dut.u_soc.x_arvalid[2]), .arready (dut.u_soc.x_arready[2]),
        .rdata (dut.u_soc.rdata2), .rresp (dut.u_soc.rresp2), .rvalid (dut.u_soc.x_rvalid[2]), .rready (dut.u_soc.x_rready[2]));
    apb_checker #(.NAME("APB"), .NS(4)) chk_apb (                       // Rev 2: 4 APB slaves
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .psel_vec ({dut.u_soc.psel_dma, dut.u_soc.psel_sys, dut.u_soc.psel_gpio, dut.u_soc.psel_uart}),
        .pstrb (dut.u_soc.pstrb),
        .psel (dut.u_soc.psel_uart | dut.u_soc.psel_gpio | dut.u_soc.psel_sys | dut.u_soc.psel_dma),
        .penable (dut.u_soc.penable),
        .pwrite (dut.u_soc.pwrite), .paddr (dut.u_soc.paddr), .pwdata (dut.u_soc.pwdata),
        .pready (dut.u_soc.u_bridge.pready), .pslverr (dut.u_soc.u_bridge.pslverr));
    axil_checker #(.NAME("AXI fab")) chk_f (                            // Rev 2: after the arbiter
        .clk (clk), .rst_n (dut.u_soc.rst_n),
        .awaddr (dut.u_soc.f_awaddr), .awvalid (dut.u_soc.f_awvalid), .awready (dut.u_soc.f_awready),
        .wdata (dut.u_soc.f_wdata), .wstrb (dut.u_soc.f_wstrb), .wvalid (dut.u_soc.f_wvalid), .wready (dut.u_soc.f_wready),
        .bresp (dut.u_soc.f_bresp), .bvalid (dut.u_soc.f_bvalid), .bready (dut.u_soc.f_bready),
        .araddr (dut.u_soc.f_araddr), .arvalid (dut.u_soc.f_arvalid), .arready (dut.u_soc.f_arready),
        .rdata (dut.u_soc.f_rdata), .rresp (dut.u_soc.f_rresp), .rvalid (dut.u_soc.f_rvalid), .rready (dut.u_soc.f_rready));

    // ---------------- pipeline and bus statistics ----------------
    integer n_cycles = 0, n_retired = 0, n_freeze = 0, n_stall = 0, n_flush = 0, n_sleep = 0, n_irq = 0;
    integer n_bus = 0;
    always @(posedge clk) if (dut.u_soc.rst_n) begin
        n_cycles = n_cycles + 1;
        if (dut.d_retire) n_retired = n_retired + 1;
        if (dut.d_freeze) n_freeze  = n_freeze  + 1;
        if (dut.d_stall)  n_stall   = n_stall   + 1;
        if (dut.d_flush)  n_flush   = n_flush   + 1;
        if (dut.d_sleep)  n_sleep   = n_sleep   + 1;
        if (dut.u_soc.u_cpu.irq_take && !dut.d_freeze) n_irq = n_irq + 1;
        if (dut.u_soc.ddone) n_bus = n_bus + 1;
    end
`endif

    // ---------------- UART monitor: uart_tx -> lines ----------------
    integer        n_lines = 0, errors = 0, k;
    reg [7:0]      b;
    reg [8*16-1:0] line_buf = 0, last_line = 0;
    initial begin : monitor
        forever begin
            @(negedge uart_tx);
            #(BIT_TIME * 1.5);                          // middle of bit 0
            for (k = 0; k < 8; k = k + 1) begin
                b[k] = uart_tx;
                #(BIT_TIME);
            end
            if (b == 8'h0A) begin
                last_line = line_buf; line_buf = 0; n_lines = n_lines + 1;
                $display("[%0t] uart_tx line %0d: \"%0s\"", $time, n_lines, last_line);
            end
            else if (b != 8'h0D) line_buf = {line_buf[8*15-1:0], b};
        end
    end

    // ---------------- helpers ----------------
    task send_byte(input [7:0] data);
        integer j;
        begin
            uart_rx = 1'b0; #(BIT_TIME);
            for (j = 0; j < 8; j = j + 1) begin uart_rx = data[j]; #(BIT_TIME); end
            uart_rx = 1'b1; #(BIT_TIME);
            $display("[%0t] uart_rx <- 0x%02h", $time, data);
        end
    endtask

    task wait_lines(input integer n);
        integer guard;
        begin
            guard = 0;
            while (n_lines < n && guard < 4000) begin #(BIT_TIME * 10); guard = guard + 1; end
            if (n_lines < n) begin $display("ERROR: line %0d never arrived", n); errors = errors + 1; end
        end
    endtask

    task check_line(input [8*16-1:0] expect);
        if (last_line !== expect) begin
            $display("ERROR: line = \"%0s\", expected \"%0s\"", last_line, expect);
            errors = errors + 1;
        end
    endtask

    task check_gpio(input integer expect, input integer tol);
        if ((gpio_out > expect + tol) || (gpio_out + tol < expect)) begin
            $display("ERROR: gpio_out = %0d, expected %0d +- %0d", gpio_out, expect, tol);
            errors = errors + 1;
        end else
            $display("[%0t] gpio_out = %0d (expected %0d +- %0d)", $time, gpio_out, expect, tol);
    endtask

    task check_pwm(input integer hi_exp, input integer lo_exp);
        integer hi, lo;
        begin
            hi = 0; lo = 0;
            @(posedge pwm_out); @(negedge clk);
            while (pwm_out === 1'b1) begin hi = hi + 1; @(negedge clk); end
            while (pwm_out === 1'b0) begin lo = lo + 1; @(negedge clk); end
            $display("[%0t] pwm_out: %0d clocks high, %0d low (duty %0d %%)", $time, hi, lo, hi * 100 / (hi + lo));
            if (hi !== hi_exp || lo !== lo_exp) begin
                $display("ERROR: expected %0d high, %0d low", hi_exp, lo_exp);
                errors = errors + 1;
            end
        end
    endtask

    function integer line_code(input [8*16-1:0] l);       // "Ax=ddd" -> ddd
        line_code = (l[23:16] - 8'h30) * 100 + (l[15:8] - 8'h30) * 10 + (l[7:0] - 8'h30);
    endfunction

    task check_loop(input integer expect);                 // loopback: line and LEDs near expect
        begin
            if (last_line[39:32] !== "2" || (line_code(last_line) > expect + 4) || (line_code(last_line) + 4 < expect)) begin
                $display("ERROR: loopback line \"%0s\", expected A2=%0d +- 4", last_line, expect);
                errors = errors + 1;
            end else
                $display("[%0t] loopback line \"%0s\" (expected %0d +- 4, vrc = %0.3f V)", $time, last_line, expect, vrc);
            check_gpio(expect, 4);
        end
    endtask

    // ---------------- test sequence ----------------
    integer n0;
`ifdef EXP_LOAD
    initial begin
        #(CLK_PERIOD * 10.3);
        rst_n = 1'b1;
        repeat (10) begin
            #(CLK_PERIOD * 200000);
            vin0 = vin0 + 0.2;
        end
        if (n_lines < 5) begin $display("ERROR: only %0d lines", n_lines); errors = errors + 1; end
        finish_test;
    end
`else
    initial begin
`ifndef NO_VCD
        $dumpfile("tb_soc.vcd");
        $dumpvars(0, tb_soc);
`endif
        #(CLK_PERIOD * 10.3);
        rst_n = 1'b1;

        // 1. boot line
        wait_lines(1);
        check_line("P5 OK!");

        // 2. first ADC line
        wait_lines(2);
        check_line("A0=077");
        check_gpio(code_of(vin0), 0);

        // 3. PWM 25 %: CMP = 64, LOAD = 255, tick every 4 clocks
        check_pwm(256, 768);

        // 4. a new input voltage
        vin0 = 2.500;
        wait_lines(3);
        check_line("A0=193");
        check_gpio(code_of(vin0), 0);

        // 5. +1 LSB: the LEDs follow, but no line (dead band)
        vin0 = 2.510;
        n0 = n_lines;
        #(CLK_PERIOD * 40000);
        if (n_lines != n0) begin
            $display("ERROR: a line was printed for a 1 LSB change: \"%0s\"", last_line);
            errors = errors + 1;
        end else
            $display("[%0t] no line for a 1 LSB change (dead band)", $time);
        check_gpio(code_of(vin0), 0);

`ifndef GATE_LEVEL
        // 6. switch 0 -> channel 1
        gpio_in = 8'h01;
        wait_lines(n_lines + 1);
        check_line("A1=038");
        check_gpio(code_of(vin1), 0);
`endif

        // 7. UART RX interrupt: 0x80 -> PWM 50 %
        send_byte(8'h80);
        #(CLK_PERIOD * 300);
        check_pwm(512, 512);

`ifndef GATE_LEVEL
        // 8. loopback PWM -> RC -> ADC channel 2 (no waveform: long settling)
`ifndef NO_VCD
        $dumpoff;
`endif
        gpio_in = 8'h02;
        #(CLK_PERIOD * TAU * 6);
        check_loop(128);
        send_byte(8'hC0);
        #(CLK_PERIOD * TAU * 6);
        check_loop(192);
`ifndef NO_VCD
        $dumpon;
`endif

        // 9. error answers on purpose: BTN0 -> DECERR, BTN1 -> SLVERR
        if (bus_err !== 1'b0) begin $display("ERROR: bus_err = 1 before the error test"); errors = errors + 1; end
        gpio_in = 8'h12;
        #(CLK_PERIOD * 3000);
        gpio_in = 8'h22;
        #(CLK_PERIOD * 3000);
        gpio_in = 8'h00;
        if (bus_err !== 1'b1 || chk_m.n_decerr < 1 || chk_m.n_slverr < 1 || chk_apb.n_slverr < 1) begin
            $display("ERROR: error answers not seen (bus_err %b, DECERR %0d, SLVERR %0d)",
                     bus_err, chk_m.n_decerr, chk_m.n_slverr);
            errors = errors + 1;
        end else
            $display("[%0t] bus_err = 1: %0d DECERR (hole at 0x80), %0d SLVERR (write to GPIO IN)",
                     $time, chk_m.n_decerr, chk_m.n_slverr);
`else
        if (bus_err !== 1'b0) begin $display("ERROR: bus_err = 1"); errors = errors + 1; end
`endif
        finish_test;
    end
`endif

    // ---------------- final report ----------------
    task finish_test;
        begin
            if (halted) begin $display("ERROR: CPU halted"); errors = errors + 1; end
`ifndef GATE_LEVEL
            chk_m.report; chk_s0.report; chk_s1.report; chk_s2.report; chk_apb.report; chk_f.report;
            errors = errors + chk_m.errors + chk_s0.errors + chk_s1.errors + chk_s2.errors + chk_apb.errors + chk_f.errors;
            $display("Pipeline: %0d instructions in %0d cycles, %0d asleep (WFI) = %0d %%",
                     n_retired, n_cycles, n_sleep, n_sleep * 100 / n_cycles);
            $display("Active CPI = (cycles - asleep) / instructions = %0d.%02d",
                     (n_cycles - n_sleep) / n_retired, ((n_cycles - n_sleep) * 100 / n_retired) % 100);
            $display("Lost cycles: %0d bus wait (freeze), %0d branch/redirect flush, %0d hazard stall",
                     n_freeze, n_flush, n_stall);
            $display("Interrupts taken: %0d, bus transfers: %0d", n_irq, n_bus);
`endif
            $display("UART: %0d lines", n_lines);
            if (errors == 0) $display("PASS: tb_soc, P5 SoC system test (Vu Quoc Anh, SE203519)");
            else             $display("TEST FAILED: %0d errors", errors);
            $finish;
        end
    endtask

    // ---------------- safety timeout ----------------
    initial begin
`ifdef GLS_TIMEOUT_US
        #(`GLS_TIMEOUT_US * 1000.0 * NS);         // Rev 2: SDF GLS that may fail (ss)
`elsif TB_REAL_CPB
        #(CLK_PERIOD * 12000000.0);
`else
        #(CLK_PERIOD * 3000000.0);
`endif
        $display("ERROR: timeout");
        errors = errors + 1;
        finish_test;
    end
endmodule
