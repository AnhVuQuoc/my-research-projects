// =============================================================================
// File        : tb_risc8_uart_irq.v
// Module      : tb_risc8_uart_irq
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Chip-level test of the interrupt firmware (boot_echo_irq.asm).
//   Part 1  directed: "OK!\r\n" after reset, then 3 single bytes echoed.
//   Part 2  random: 64 random bytes sent back to back (no idle time between
//           frames) with a sender baud error of -1% .. +1% per frame. Every
//           byte must come back in order, with no RX overrun and no TX
//           overrun (the ISR keeps up with the line), and the CPU must be
//           asleep (WFI) most of the time.
//   Reference model: the queue of bytes sent (the echo is the identity).
//   Reports the share of clocks the CPU spent in WFI sleep and the number of
//   interrupts taken.
//   CPB = 16 clocks per bit (RTL speed-up, same as the course testbench).
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_risc8_uart_irq;

    localparam integer CPB = 16;
    localparam real    TCLK = 5.0;
    localparam real    TBIT = CPB * TCLK;

    reg  clk = 1'b0, rst_n = 1'b0, uart_rx = 1'b1;
    wire uart_tx, halted;
    always #(TCLK / 2.0) clk = ~clk;

    risc8_uart_top #(.CLKS_PER_BIT(CPB)) DUT (
        .clk(clk), .rst_n(rst_n), .uart_rx(uart_rx), .uart_tx(uart_tx), .halted(halted));

    // ---- line monitor on uart_tx ---------------------------------------------
    reg [7:0] got [0:255];
    integer   got_n = 0, bad_stop = 0, mi;
    reg [7:0] mb;
    initial begin : monitor
        forever begin
            @(negedge uart_tx);
            #(TBIT * 1.5);
            for (mi = 0; mi < 8; mi = mi + 1) begin mb[mi] = uart_tx; #(TBIT); end
            if (uart_tx !== 1'b1) bad_stop = bad_stop + 1;
            got[got_n] = mb; got_n = got_n + 1;
        end
    end

    task send_frame(input [7:0] d, input real tbit);
        integer k;
        begin
            uart_rx = 1'b0; #(tbit);
            for (k = 0; k < 8; k = k + 1) begin uart_rx = d[k]; #(tbit); end
            uart_rx = 1'b1; #(tbit);
        end
    endtask

    // ---- activity counters ------------------------------------------------------
    integer clocks = 0, sleep_clocks = 0, irqs = 0;
    reg     counting = 1'b0;
    always @(posedge clk) if (counting) begin
        clocks = clocks + 1;
        if (DUT.u_cpu.irq_sleep) sleep_clocks = sleep_clocks + 1;
        if (DUT.u_cpu.irq_take)  irqs = irqs + 1;
    end

    integer errors = 0, checks = 0, i, seed = 4242, guard;
    reg [7:0] exp_q [0:255];
    reg [7:0] b;
    real e;

    task expect_byte(input integer idx, input [7:0] v);
        begin
            checks = checks + 1;
            if (got_n <= idx) begin errors = errors + 1; $display("ERROR: byte %0d never arrived", idx); end
            else if (got[idx] !== v) begin
                errors = errors + 1;
                $display("ERROR: byte %0d = %02h, expected %02h", idx, got[idx], v);
            end
        end
    endtask

    task wait_bytes(input integer n);
        begin
            guard = 0;
            while (got_n < n && guard < 2000) begin #(TBIT); guard = guard + 1; end
        end
    endtask

    initial begin
        $display("==============================================================");
        $display(" tb_risc8_uart_irq : interrupt echo firmware (Vu Quoc Anh, SE203519)");
        $display("==============================================================");
        #(TCLK * 10) rst_n = 1'b1;

        // ---- Part 1: directed --------------------------------------------------
        $display("Part 1: boot message and 3 single bytes");
        wait_bytes(5);
        expect_byte(0, "O"); expect_byte(1, "K"); expect_byte(2, "!");
        expect_byte(3, 8'h0D); expect_byte(4, 8'h0A);
        #(TBIT * 5);
        checks = checks + 1;
        if (!DUT.u_cpu.irq_sleep) begin errors = errors + 1; $display("ERROR: CPU not asleep after boot"); end
        send_frame("A", TBIT); wait_bytes(6); expect_byte(5, "A");
        send_frame(8'h00, TBIT); wait_bytes(7); expect_byte(6, 8'h00);
        send_frame(8'hFF, TBIT); wait_bytes(8); expect_byte(7, 8'hFF);
        $display("  Part 1 done: %0d checks, %0d errors", checks, errors);

        // ---- Part 2: 64 random bytes back to back ---------------------------
        $display("Part 2: 64 random bytes back to back, baud error -1%% .. +1%%");
        #(TBIT * 4);
        counting = 1'b1;
        for (i = 0; i < 64; i = i + 1) begin
            b = $random(seed); exp_q[i] = b;
            e = ($random(seed) % 101) / 10000.0;
            send_frame(b, TBIT * (1.0 + e));
        end
        wait_bytes(8 + 64);
        #(TBIT * 2);
        counting = 1'b0;
        for (i = 0; i < 64; i = i + 1) expect_byte(8 + i, exp_q[i]);
        checks = checks + 4;
        if (got_n != 72)              begin errors = errors + 1; $display("ERROR: %0d bytes echoed, expected 72", got_n); end
        if (bad_stop != 0)            begin errors = errors + 1; $display("ERROR: %0d bad stop bits", bad_stop); end
        if (DUT.u_uart.rx_ovr || DUT.u_uart.frame_err || DUT.u_uart.tx_ovr)
                                      begin errors = errors + 1; $display("ERROR: UART error flag set"); end
        if (halted)                   begin errors = errors + 1; $display("ERROR: CPU halted"); end
        checks = checks + 1;
        if (irqs != 64) begin errors = errors + 1; $display("ERROR: %0d interrupts taken, expected 64", irqs); end
        $display("  Part 2 done: %0d checks, %0d errors", checks, errors);
        $display("  CPU asleep %0d of %0d clocks (%0.1f%%), %0d interrupts, %0.1f awake clocks per byte",
                 sleep_clocks, clocks, 100.0 * sleep_clocks / clocks, irqs, (clocks - sleep_clocks) / 64.0);

        if (errors == 0)
            $display("PASS: tb_risc8_uart_irq (Vu Quoc Anh, SE203519) %0d checks, 0 errors", checks);
        else
            $display("FAILED: tb_risc8_uart_irq (Vu Quoc Anh, SE203519) %0d checks, %0d errors", checks, errors);
        $finish;
    end

    initial begin
        #(TBIT * 10 * 400);
        $display("FAILED: tb_risc8_uart_irq (Vu Quoc Anh, SE203519) timeout");
        $finish;
    end

endmodule

`default_nettype wire
