// =============================================================================
// File        : tb_cosim.v
// Module      : tb_cosim
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Co-simulation server: the real Python driver (python/p5_soc.py)
//               runs against the RTL of the PYNQ-Z2 block, before any board.
//               Python writes one command per line into sim/cosim_cmd.fifo:
//                 W <addr hex> <data hex>   AXI4-Lite write, answers "0"
//                 R <addr hex> 0            AXI4-Lite read, answers the data
//                 T <clocks hex> 0          let the clock run, answers "0"
//                 Q 0 0                     end of the simulation
//               and reads the answers from sim/cosim_rsp.fifo. Every
//               transfer is followed by 20 idle clocks, so polling loops in
//               Python also move simulated time forward.
//               Started by python/test_cosim.py (CLKS_PER_BIT = 16).
// =============================================================================
`timescale 1ns / 1ps

module tb_cosim;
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

    p5_pynq_core #(.CLKS_PER_BIT(16), .MEM_FILE("../fpga/firmware.mem")) dut (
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
    task axi_write(input [11:0] a, input [31:0] d);
        begin
            @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1; bready = 1;
            @(posedge clk); while (!(awready && wready)) @(posedge clk);
            @(negedge clk); awvalid = 0; wvalid = 0;
            while (!bvalid) @(posedge clk);
            @(posedge clk); @(negedge clk); bready = 0;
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

    // ---------------- command server ----------------
    integer fin, fout, r, n;
    reg [7:0]  cmd;
    reg [31:0] ca, cd;
    initial begin
        repeat (5) @(posedge clk);
        aresetn = 1'b1;
        fin  = $fopen("cosim_cmd.fifo", "r");
        fout = $fopen("cosim_rsp.fifo", "w");
        forever begin
            r = $fscanf(fin, " %c %h %h", cmd, ca, cd);
            if (r != 3) begin $display("cosim: input closed"); $finish; end
            case (cmd)
                "W": begin axi_write(ca[11:0], cd); $fdisplay(fout, "0"); end
                "R": begin axi_read(ca[11:0]);     $fdisplay(fout, "%h", rd); end
                "T": begin repeat (ca) @(posedge clk); $fdisplay(fout, "0"); end
                default: begin
                    $display("cosim: done at %0t ns, %0d host transfers, %0d protocol errors",
                             $time / 1000, chk.n_b + chk.n_r, chk.errors);
                    $fdisplay(fout, "0"); $fflush(fout); $finish;
                end
            endcase
            $fflush(fout);
            if (cmd != "T") repeat (20) @(posedge clk);
        end
    end
endmodule
