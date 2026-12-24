// =============================================================================
// File        : tb_basys3.v
// Module      : tb_basys3
// Project     : Phase 4, RISC-8 + UART, FPGA prototype on Digilent Basys 3
// Author      : Vu Quoc Anh (SE203519)
// Job         : Board-level test of risc8_uart_basys3 with the real board
//               numbers: 100 MHz clock, 115200 baud (868 clocks per bit),
//               reset from btnC. A PC model checks "OK!\r\n" after reset, then
//               types "A", "z", 0x55 and checks each echo. Also checks that the
//               chip did not halt and that the RX / TX LEDs lit up.
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module tb_basys3;

    localparam real TCLK = 10.0;                         // 100 MHz
    localparam real TBIT = 1.0e9 / 115200.0;             // 8680.6 ns, the PC's exact baud

    reg  clk = 1'b0, btnC = 1'b1, RsRx = 1'b1;
    wire RsTx;
    wire [15:0] led;
    always #(TCLK / 2.0) clk = ~clk;

    risc8_uart_basys3 DUT (.clk(clk), .btnC(btnC), .RsRx(RsRx), .RsTx(RsTx), .led(led));

    // ---- PC receiver (decodes RsTx) -------------------------------------------
    reg [7:0] got [0:31];
    integer   got_n = 0, k;
    reg [7:0] b;
    initial begin : pc_rx
        forever begin
            @(negedge RsTx);
            #(TBIT * 1.5);
            for (k = 0; k < 8; k = k + 1) begin b[k] = RsTx; #(TBIT); end
            got[got_n] = b; got_n = got_n + 1;
            $display("[%t] PC received 0x%02h '%c'", $time, b, (b >= 8'h20) ? b : 8'h2E);
        end
    end

    // ---- PC transmitter (drives RsRx) ------------------------------------------
    task pc_send(input [7:0] d);
        integer j;
        begin
            RsRx = 1'b0; #(TBIT);
            for (j = 0; j < 8; j = j + 1) begin RsRx = d[j]; #(TBIT); end
            RsRx = 1'b1; #(TBIT);
        end
    endtask

    task wait_bytes(input integer n);
        integer guard;
        begin
            guard = 0;
            while (got_n < n && guard < 200) begin #(TBIT); guard = guard + 1; end
        end
    endtask

    integer errors = 0, checks = 0;
    reg     rx_led_seen = 1'b0, tx_led_seen = 1'b0;
    always @(posedge clk) begin
        if (led[1]) rx_led_seen <= 1'b1;
        if (led[2]) tx_led_seen <= 1'b1;
    end

    task expect_byte(input integer i, input [7:0] v);
        begin
            checks = checks + 1;
            if (got_n <= i || got[i] !== v) begin
                errors = errors + 1;
                $display("ERROR: byte %0d expected 0x%02h", i, v);
            end
        end
    endtask

    initial begin
        $timeformat(-6, 1, " us", 9);
        $display("==============================================================");
        $display(" tb_basys3 : Basys 3 prototype, 100 MHz, 115200 baud (Vu Quoc Anh, SE203519)");
        $display("==============================================================");
        #(TCLK * 20) btnC = 1'b0;                        // release the reset button
        wait_bytes(5);
        expect_byte(0, "O"); expect_byte(1, "K"); expect_byte(2, "!");
        expect_byte(3, 8'h0D); expect_byte(4, 8'h0A);
        pc_send("A");  wait_bytes(6); expect_byte(5, "A");
        pc_send("z");  wait_bytes(7); expect_byte(6, "z");
        pc_send(8'h55); wait_bytes(8); expect_byte(7, 8'h55);
        checks = checks + 3;
        if (led[0])       begin errors = errors + 1; $display("ERROR: chip halted"); end
        if (!rx_led_seen) begin errors = errors + 1; $display("ERROR: RX LED never lit"); end
        if (!tx_led_seen) begin errors = errors + 1; $display("ERROR: TX LED never lit"); end
        if (errors == 0)
            $display("PASS: tb_basys3 (Vu Quoc Anh, SE203519) %0d checks, 0 errors", checks);
        else
            $display("FAILED: tb_basys3 (Vu Quoc Anh, SE203519) %0d errors", errors);
        $finish;
    end

endmodule

`default_nettype wire
