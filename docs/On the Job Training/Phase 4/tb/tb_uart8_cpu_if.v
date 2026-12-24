// =============================================================================
// File        : tb_uart8_cpu_if.v
// Module      : tb_uart8_cpu_if
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Self-checking testbench for uart8_cpu_if (with uart_tx, uart_rx).
//   The CPU side is driven like the CPU MEM stage: cs / we / addr / wdata set
//   after a falling edge, rdata sampled at the next rising edge (1 clock per
//   access). The serial side uses a line BFM (send_frame) with a real-valued
//   bit time, so the baud of the sender can differ from the receiver, and a
//   line monitor that decodes uart_tx.
//   Part 1  directed: reset values, TX single / back to back / overrun,
//           RX, overrun, framing error, break, glitch, W1C, interrupts,
//           unused addresses.
//   Part 2  random: 400 RX frames with a random baud error in -2% .. +2% and
//           random gaps (0 allowed, back to back), checked against a model of
//           the 1-byte RX buffer; 300 TX bytes written as fast as STATUS[0]
//           allows, checked against the monitor queue, plus frame spacing.
//   Part 3  baud-error sweep, -6% .. +6% in 0.5% steps, 40 frames each:
//           reports the tolerance and checks that +-3% passes.
//   CPB = 16 clocks per bit for speed.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_uart8_cpu_if;

    localparam integer CPB = 16;
    localparam real    TCLK = 5.0;
    localparam real    TBIT = CPB * TCLK;

    reg        clk = 1'b0, rst_n = 1'b0;
    reg        cs = 1'b0, we = 1'b0;
    reg  [3:0] addr = 4'h0;
    reg  [7:0] wdata = 8'h00;
    wire [7:0] rdata;
    wire       irq, uart_tx;
    reg        line = 1'b1;                               // uart_rx pin

    always #(TCLK / 2.0) clk = ~clk;

    uart8_cpu_if #(.CLKS_PER_BIT(CPB)) DUT (
        .clk(clk), .rst_n(rst_n), .cs(cs), .we(we), .addr(addr), .wdata(wdata),
        .rdata(rdata), .irq(irq), .uart_rx(line), .uart_tx(uart_tx));

    integer errors = 0, checks = 0;

    task check8(input [8*24-1:0] what, input [7:0] got, input [7:0] exp);
        begin
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                $display("ERROR t=%0t %0s: got %02h, expected %02h", $time, what, got, exp);
            end
        end
    endtask

    // ---- CPU bus -------------------------------------------------------------------
    reg [7:0] rd;
    task bus_wr(input [3:0] a, input [7:0] d);
        begin
            @(negedge clk); cs = 1; we = 1; addr = a; wdata = d;
            @(posedge clk); @(negedge clk); cs = 0; we = 0;
        end
    endtask
    task bus_rd(input [3:0] a);
        begin
            @(negedge clk); cs = 1; we = 0; addr = a;
            @(posedge clk); rd = rdata;                   // value the CPU would latch
            @(negedge clk); cs = 0;
        end
    endtask
    task peek(input [3:0] a);                             // look without an access (no side effect)
        begin
            @(negedge clk); addr = a; #0.1 rd = rdata;
        end
    endtask

    // ---- line BFM ------------------------------------------------------------------------
    task send_frame(input [7:0] d, input real tbit, input stop);
        integer k;
        begin
            line = 1'b0; #(tbit);
            for (k = 0; k < 8; k = k + 1) begin line = d[k]; #(tbit); end
            line = stop; #(tbit);
            line = 1'b1;
        end
    endtask

    // ---- line monitor (decodes uart_tx) --------------------------------------------
    reg [7:0] mon_q [0:1023];
    real      mon_start [0:1023];
    integer   mon_n = 0, mon_bad = 0;
    reg [7:0] mb;
    integer   mi;
    initial begin : monitor
        forever begin
            @(negedge uart_tx);
            mon_start[mon_n] = $realtime;
            #(TBIT * 1.5);
            for (mi = 0; mi < 8; mi = mi + 1) begin mb[mi] = uart_tx; #(TBIT); end
            if (uart_tx !== 1'b1) mon_bad = mon_bad + 1;
            mon_q[mon_n] = mb; mon_n = mon_n + 1;
        end
    end

    integer i, j, n, seed, got_n, pass_n;
    reg [7:0] b;
    real e, tb_bit;
    reg [7:0] sent [0:1023];

    initial begin
        $display("==============================================================");
        $display(" tb_uart8_cpu_if : UART peripheral (Vu Quoc Anh, SE203519)");
        $display(" CPB = %0d clocks per bit, clock %0.1f ns", CPB, TCLK);
        $display("==============================================================");
        seed = 20260;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        repeat (3) @(posedge clk);

        // ================= Part 1: directed =================================
        $display("Part 1: directed");
        // 1. reset values
        bus_rd(4'h1); check8("STATUS after reset", rd, 8'h00);
        bus_rd(4'h3); check8("IRQ_EN after reset", rd, 8'h00);
        bus_rd(4'h2); check8("RXDATA after reset", rd, 8'h00);
        check8("uart_tx idle", {7'b0, uart_tx}, 8'h01);
        check8("irq after reset", {7'b0, irq}, 8'h00);

        // 2. TX one byte
        bus_wr(4'h0, 8'hA5);
        peek(4'h1); check8("STATUS during TX", rd & 8'h05, 8'h04);   // THR already moved to the shifter
        #(TBIT * 11);
        check8("TX byte 1", mon_q[0], 8'hA5);
        peek(4'h1); check8("STATUS after TX", rd, 8'h00);

        // 3. TX back to back: 2 bytes accepted, a 3rd while THR full -> TX_OVR
        bus_wr(4'h0, 8'h11);                              // goes to the shifter
        bus_wr(4'h0, 8'h22);                              // waits in the THR
        peek(4'h1); check8("TX_FULL with 2 queued", rd & 8'h01, 8'h01);
        bus_wr(4'h0, 8'h33);                              // THR full: dropped
        peek(4'h1); check8("TX_OVR set", rd & 8'h20, 8'h20);
        #(TBIT * 22);
        check8("TX b2b byte 1", mon_q[1], 8'h11);
        check8("TX b2b byte 2", mon_q[2], 8'h22);
        check8("TX monitor count", mon_n[7:0], 8'd3);  // 0x33 never sent
        checks = checks + 1;
        if (mon_start[2] - mon_start[1] > TBIT * 10 + 3 * TCLK) begin
            errors = errors + 1; $display("ERROR: back-to-back gap %0.1f ns", mon_start[2] - mon_start[1] - TBIT * 10);
        end
        bus_wr(4'h1, 8'h20);                              // W1C TX_OVR
        peek(4'h1); check8("TX_OVR cleared", rd, 8'h00);

        // 3b. write in the very clock the THR moves to the shifter (THR full
        //     at that edge, empty after it): the byte must be accepted
        bus_wr(4'h0, 8'h44);                              // shifter
        bus_wr(4'h0, 8'h45);                              // THR
        @(negedge clk);
        while (!DUT.tx_start) @(negedge clk);             // this clock: THR -> shifter
        cs = 1; we = 1; addr = 4'h0; wdata = 8'h46;
        @(posedge clk); @(negedge clk); cs = 0; we = 0;
        peek(4'h1); check8("write at THR hand-over", rd & 8'h21, 8'h01);
        #(TBIT * 32);
        check8("hand-over byte 1", mon_q[3], 8'h44);
        check8("hand-over byte 2", mon_q[4], 8'h45);
        check8("hand-over byte 3", mon_q[5], 8'h46);

        // 4. RX one byte, interrupt on RX_VALID
        bus_wr(4'h3, 8'h01);
        send_frame(8'h3C, TBIT, 1'b1);
        #(TBIT * 0.6);
        peek(4'h1); check8("RX_VALID set", rd & 8'h02, 8'h02);
        check8("irq on RX", {7'b0, irq}, 8'h01);
        bus_rd(4'h2); check8("RXDATA", rd, 8'h3C);
        peek(4'h1); check8("RX_VALID cleared by read", rd & 8'h02, 8'h00);
        check8("irq dropped", {7'b0, irq}, 8'h00);

        // 5. overrun: 2 frames, no read -> first byte kept, RX_OVR = 1
        //    (interrupts masked: RX_VALID and RX_OVR must not raise irq)
        bus_wr(4'h3, 8'h00);
        send_frame(8'h01, TBIT, 1'b1);
        send_frame(8'h02, TBIT, 1'b1);
        #(TBIT * 0.6);
        peek(4'h1); check8("RX_OVR + RX_VALID", rd & 8'h0A, 8'h0A);
        check8("irq masked (IRQ_EN = 0)", {7'b0, irq}, 8'h00);
        bus_wr(4'h3, 8'h02);                              // TX-empty only: THR is empty
        check8("irq from TX source", {7'b0, irq}, 8'h01);
        bus_wr(4'h3, 8'h04);                              // error only
        check8("irq from error source", {7'b0, irq}, 8'h01);
        bus_wr(4'h3, 8'h01);                              // RX only
        check8("irq from RX source", {7'b0, irq}, 8'h01);
        bus_wr(4'h3, 8'h00);
        bus_rd(4'h2); check8("RXDATA keeps 1st byte", rd, 8'h01);
        bus_wr(4'h1, 8'h08);
        peek(4'h1); check8("RX_OVR cleared", rd, 8'h00);

        // 6. framing error, then a break (line low 3 frames), then a good byte
        send_frame(8'h55, TBIT, 1'b0);                    // stop bit = 0
        line = 1'b0;
        #(TBIT * 30);                                     // break
        line = 1'b1;
        #(TBIT * 2);
        peek(4'h1); check8("FRAME_ERR only", rd, 8'h10);
        bus_wr(4'h3, 8'h04);                              // error interrupt only
        check8("irq on error", {7'b0, irq}, 8'h01);
        bus_wr(4'h1, 8'h10);
        peek(4'h1); check8("FRAME_ERR cleared", rd, 8'h00);
        check8("irq dropped (err)", {7'b0, irq}, 8'h00);
        send_frame(8'hC3, TBIT, 1'b1);
        #(TBIT * 0.6);
        bus_rd(4'h2); check8("RX after break", rd, 8'hC3);

        // 7. glitch shorter than half a bit: no frame
        line = 1'b0; #(TBIT * 0.3); line = 1'b1;
        #(TBIT * 12);
        peek(4'h1); check8("glitch ignored", rd, 8'h00);

        // 8. W1C does not touch other bits; set wins over clear
        bus_wr(4'h1, 8'hFF);
        peek(4'h1); check8("W1C on clean flags", rd, 8'h00);

        // 9. TX-empty interrupt and IRQ_EN read back
        bus_wr(4'h3, 8'h02);
        bus_rd(4'h3); check8("IRQ_EN readback", rd, 8'h02);
        check8("irq THR empty", {7'b0, irq}, 8'h01);
        bus_wr(4'h0, 8'h77); bus_wr(4'h0, 8'h78);         // THR full now
        peek(4'h1); check8("THR full -> no TX irq", {7'b0, irq}, 8'h00);
        #(TBIT * 22);
        check8("irq THR empty again", {7'b0, irq}, 8'h01);
        bus_wr(4'h3, 8'h00);

        // 10. unused addresses read 0
        for (i = 4; i < 16; i = i + 1) begin
            bus_rd(i[3:0]); check8("unused address", rd, 8'h00);
        end
        $display("  Part 1 done: %0d checks, %0d errors", checks, errors);

        // ================= Part 2: random ======================================
        $display("Part 2: random RX (baud error -2%%..+2%%, random gaps) and TX");
        got_n = 0;
        fork
            begin : rx_sender
                for (n = 0; n < 400; n = n + 1) begin
                    b = $random(seed);
                    sent[n] = b;
                    e = (($random(seed) % 201) / 10000.0);           // -0.0200 .. +0.0200
                    tb_bit = TBIT * (1.0 + e);
                    send_frame(b, tb_bit, 1'b1);
                    #(tb_bit * ($unsigned($random(seed)) % 3) * 0.5); // gap 0, 0.5 or 1 bit
                end
                #(TBIT * 2);
            end
            begin : rx_reader                             // reads within 1 frame: never overruns
                while (got_n < 400) begin
                    @(negedge clk); addr = 4'h1; #0.1;
                    if (rdata[1]) begin
                        bus_rd(4'h2);
                        check8("random RX byte", rd, sent[got_n]);
                        got_n = got_n + 1;
                    end
                end
            end
        join
        peek(4'h1); check8("no RX error flags", rd & 8'h18, 8'h00);

        j = mon_n;                                        // TX: as fast as STATUS[0] allows
        for (n = 0; n < 300; n = n + 1) begin
            peek(4'h1);
            while (rd[0]) peek(4'h1);
            b = $random(seed); sent[n] = b;
            bus_wr(4'h0, b);
        end
        #(TBIT * 25);
        for (n = 0; n < 300; n = n + 1) check8("random TX byte", mon_q[j + n], sent[n]);
        for (n = 1; n < 300; n = n + 1) begin
            checks = checks + 1;
            if (mon_start[j + n] - mon_start[j + n - 1] > TBIT * 10 + 3 * TCLK) begin
                errors = errors + 1;
                $display("ERROR: TX gap between frames %0d and %0d", n - 1, n);
            end
        end
        check8("TX stop bits", mon_bad[7:0], 8'd0);
        peek(4'h1); check8("no TX_OVR", rd & 8'h20, 8'h00);
        $display("  Part 2 done: %0d checks, %0d errors", checks, errors);

        // ================= Part 3: baud-error sweep ==============================
        $display("Part 3: baud-error sweep (40 frames per point, information + check at +-3%%)");
        for (i = -12; i <= 12; i = i + 1) begin
            e = i * 0.005;
            tb_bit = TBIT * (1.0 + e);
            pass_n = 0;
            for (n = 0; n < 40; n = n + 1) begin
                b = $random(seed);
                send_frame(b, tb_bit, 1'b1);
                #(TBIT * 0.6);
                bus_rd(4'h1);
                if (rd[1] && !rd[4]) begin
                    bus_rd(4'h2);
                    if (rd == b) pass_n = pass_n + 1;
                end
                bus_wr(4'h1, 8'h18);
                #(TBIT * 2);
            end
            $display("  sender baud error %+5.1f%% : %0d / 40 frames correct", e * 100.0, pass_n);
            if (i >= -6 && i <= 6) begin
                checks = checks + 1;
                if (pass_n != 40) begin errors = errors + 1; $display("ERROR: frames lost at %+0.1f%%", e * 100.0); end
            end
        end

        if (errors == 0)
            $display("PASS: tb_uart8_cpu_if (Vu Quoc Anh, SE203519) %0d checks, 0 errors", checks);
        else
            $display("FAILED: tb_uart8_cpu_if (Vu Quoc Anh, SE203519) %0d checks, %0d errors", checks, errors);
        $finish;
    end

endmodule

`default_nettype wire
