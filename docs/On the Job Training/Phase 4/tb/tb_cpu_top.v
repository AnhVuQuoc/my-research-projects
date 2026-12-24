// =============================================================================
// File        : tb_cpu_top.v
// Module      : tb_cpu_top
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Self-checking testbench for cpu_top ALONE (no UART). The
//               testbench plays the UART at bus level: a register model on
//               the io_* port, so every CPU access to the I/O page is seen
//               and checked clock by clock. The CPU runs the real firmware
//               in src/prog_rom.v (programs/boot_echo_irq.asm).
//   Model   0xF0 TXDATA  W   write starts a "frame": TX_FULL = 1 for a random
//                            20..60 clocks (CPU must poll before the next write)
//           0xF1 STATUS  R   bit0 TX_FULL, bit1 RX_VALID, bit2 TX_ACTIVE (as uart8_cpu_if)
//           0xF2 RXDATA  R   returns the byte, clears RX_VALID (read side effect)
//           0xF3 IRQ_EN  RW  bit0 = RX interrupt enable
//           irq = RX_VALID & IRQ_EN[0]   (level)
//   Part 1  boot: TX writes must be exactly "OK!\r\n" in order, no write while
//           TX_FULL = 1, then IRQ_EN = 0x01, then the CPU goes to sleep
//           (no bus access and a frozen PC for 300 clocks).
//   Part 2  interrupts: 40 random bytes. For each, irq rises, the ISR must read
//           RXDATA exactly once and echo the same byte to TXDATA exactly once,
//           then sleep again.
//   Always  io_cs is high for one clock per access (each access counted once),
//           io_addr is never a hole (0xF4..0xFF), halted stays 0.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_cpu_top;

    reg clk = 1'b0, rst = 1'b1;
    always #2.5 clk = ~clk;                              // 200 MHz

    wire [7:0]  pc_out, alu_out, wb_data_out;
    wire [15:0] instr_out;
    wire        zero_out, carry_out, halted;
    wire        io_cs, io_we;
    wire [3:0]  io_addr;
    wire [7:0]  io_wdata;
    reg  [7:0]  io_rdata;
    wire        irq;

    cpu_top #(.IO_ENABLE(1), .IO_PAGE(4'hF), .IRQ_VECTOR(8'h10)) DUT (
        .clk(clk), .rst(rst),
        .pc_out(pc_out), .instr_out(instr_out), .alu_out(alu_out),
        .wb_data_out(wb_data_out), .zero_out(zero_out), .carry_out(carry_out),
        .halted(halted),
        .irq(irq), .io_cs(io_cs), .io_we(io_we), .io_addr(io_addr),
        .io_wdata(io_wdata), .io_rdata(io_rdata)
    );

    // ---- bus-level UART register model -------------------------------------------
    reg        tx_full = 1'b0, rx_valid = 1'b0;
    reg  [7:0] rx_byte = 8'h00, irq_en = 8'h00;
    integer    busy = 0;
    assign irq = rx_valid & irq_en[0];

    always @(*) begin
        case (io_addr)
            4'h1:    io_rdata = {5'b0, tx_full, rx_valid, tx_full};
            4'h2:    io_rdata = rx_byte;
            4'h3:    io_rdata = irq_en;
            default: io_rdata = 8'h00;
        endcase
    end

    integer errors = 0, checks = 0, seed = 2026;
    integer n_tx = 0, n_rxrd = 0, n_en = 0, n_acc = 0;
    reg [7:0] tx_log [0:63];
    integer z;
    initial for (z = 0; z < 64; z = z + 1) tx_log[z] = 8'h00;   // no X in the waveform

    task fail(input [8*48-1:0] what);
        begin errors = errors + 1; $display("ERROR t=%0t: %0s", $time, what); end
    endtask

    always @(posedge clk) begin
        if (busy > 0) begin busy = busy - 1; if (busy == 0) tx_full <= 1'b0; end
        if (!rst && io_cs) begin
            n_acc = n_acc + 1;
            checks = checks + 1;
            if (io_addr > 4'h3) fail("access to an unmapped I/O address");
            if (io_we) begin
                case (io_addr)
                    4'h0: begin
                        checks = checks + 1;
                        if (tx_full) fail("TXDATA written while TX_FULL = 1");
                        tx_log[n_tx] = io_wdata;  n_tx = n_tx + 1;
                        tx_full <= 1'b1;  busy = 20 + ($unsigned($random(seed)) % 41);
                    end
                    4'h3: begin irq_en <= io_wdata;  n_en = n_en + 1; end
                    default: fail("write to a read-only register");
                endcase
            end else if (io_addr == 4'h2) begin
                n_rxrd = n_rxrd + 1;  rx_valid <= 1'b0;   // read side effect
            end
        end
    end

    // io_cs must never be high on two clocks for the same instruction: with this
    // firmware no two I/O instructions are back to back, so 2 high clocks in a
    // row would mean a stretched (double counted) access.
    reg io_cs_d = 1'b0;
    always @(posedge clk) begin
        io_cs_d <= io_cs & ~rst;
        if (!rst) begin
            checks = checks + 1;
            if (io_cs && io_cs_d) fail("io_cs high for 2 clocks in a row");
            if (halted)           fail("CPU halted");
        end
    end

    // ---- helpers -----------------------------------------------------------------
    task wait_tx(input integer n, input integer max_clk);
        integer k;
        begin
            k = 0;
            while (n_tx < n && k < max_clk) begin @(posedge clk); k = k + 1; end
            if (n_tx < n) fail("timeout waiting for a TX write");
        end
    endtask

    // the CPU is asleep: no bus access and no PC change for n clocks
    task check_sleep(input integer n);
        integer k, acc0;
        reg [7:0] pc0;
        begin
            repeat (20) @(posedge clk);                  // let the pipeline drain
            acc0 = n_acc;  pc0 = pc_out;
            for (k = 0; k < n; k = k + 1) begin
                @(posedge clk);
                if (pc_out !== pc0) begin fail("PC moved while asleep"); k = n; end
            end
            checks = checks + 1;
            if (n_acc != acc0) fail("bus access while asleep");
        end
    endtask

    integer i, k;
    reg [7:0] b;
    reg [8*5-1:0] boot_msg;

    initial begin
        $display("==============================================================");
        $display(" tb_cpu_top : CPU alone with a bus-level UART model");
        $display("              (Vu Quoc Anh, SE203519)");
        $display("==============================================================");
        boot_msg = {8'h4F, 8'h4B, 8'h21, 8'h0D, 8'h0A};   // "OK!\r\n"
        repeat (4) @(posedge clk);
        #1 rst = 1'b0;

        // ---- Part 1: boot ------------------------------------------------------------
        $display("Part 1: boot message, IRQ_EN, sleep");
        wait_tx(5, 2000);
        for (i = 0; i < 5; i = i + 1) begin
            checks = checks + 1;
            if (tx_log[i] !== boot_msg[8*(4-i) +: 8]) begin
                errors = errors + 1;
                $display("ERROR: boot byte %0d = %h, expected %h", i, tx_log[i], boot_msg[8*(4-i) +: 8]);
            end
        end
        k = 0;
        while (n_en == 0 && k < 500) begin @(posedge clk); k = k + 1; end
        @(posedge clk);                                  // let the register update land
        checks = checks + 1;
        if (irq_en !== 8'h01) fail("IRQ_EN not written with 0x01");
        check_sleep(300);
        $display("  boot = \"%s\" + CR LF, IRQ_EN = %h, asleep at PC %0d",
                 {tx_log[0], tx_log[1], tx_log[2]}, irq_en, pc_out);
        $display("  Part 1 done: %0d checks, %0d errors", checks, errors);

        // ---- Part 2: interrupt echo ------------------------------------------------
        $display("Part 2: 40 random RX bytes, interrupt echo");
        for (i = 0; i < 40; i = i + 1) begin
            b = $random(seed);
            @(negedge clk);  rx_byte = b;  rx_valid = 1'b1;   // irq rises
            wait_tx(6 + i, 1000);
            checks = checks + 2;
            if (tx_log[5 + i] !== b) begin
                errors = errors + 1;
                $display("ERROR: echo %0d = %h, expected %h", i, tx_log[5 + i], b);
            end
            if (n_rxrd != i + 1) fail("RXDATA not read exactly once per byte");
            check_sleep(40 + ($unsigned($random(seed)) % 100));
        end
        checks = checks + 1;
        if (n_tx != 45) fail("wrong total TX write count");
        $display("  %0d echoes, %0d RXDATA reads, %0d bus accesses in total", n_tx - 5, n_rxrd, n_acc);
        $display("  Part 2 done: %0d checks, %0d errors", checks, errors);

        if (errors == 0)
            $display("PASS: tb_cpu_top (Vu Quoc Anh, SE203519) %0d checks, 0 errors", checks);
        else
            $display("FAILED: tb_cpu_top (Vu Quoc Anh, SE203519) %0d checks, %0d errors", checks, errors);
        $finish;
    end

    initial begin #2_000_000; $display("FAILED: tb_cpu_top global timeout"); $finish; end

endmodule

`default_nettype wire
