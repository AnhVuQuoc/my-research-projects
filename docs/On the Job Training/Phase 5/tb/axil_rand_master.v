// =============================================================================
// File        : axil_rand_master.v
// Module      : axil_rand_master
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : Random AXI4-Lite master for testbenches (Rev 2). Each instance
//               owns 16 words of the slave (word addresses BASE .. BASE + 15)
//               and keeps a model of them, so two masters can share one slave
//               and still check every read byte.
//   Writes come in one of three orders (AW first, W first, together), with
//   random gaps, random WSTRB (also 0000) and junk on a channel until its VALID
//   rises. BREADY and RREADY are held low for a random time.
//   start = 1 runs N transfers, then done = 1. errors counts wrong data and
//   wrong responses (the slave model answers OKAY everywhere).
// =============================================================================
`timescale 1ns / 1ps

module axil_rand_master #(
    parameter        NAME = "M",
    parameter        SEED = 1,
    parameter [31:0] BASE = 32'h0,                  // byte address of word 0
    parameter        N    = 500,
    parameter        GAP  = 2                       // max idle clocks between transfers
) (
    input  wire        clk,
    input  wire        start,
    output reg         done = 1'b0,
    output reg  [31:0] awaddr = 0,
    output reg         awvalid = 0,
    input  wire        awready,
    output reg  [31:0] wdata = 0,
    output reg  [3:0]  wstrb = 0,
    output reg         wvalid = 0,
    input  wire        wready,
    input  wire [1:0]  bresp,
    input  wire        bvalid,
    output reg         bready = 0,
    output reg  [31:0] araddr = 0,
    output reg         arvalid = 0,
    input  wire        arready,
    input  wire [31:0] rdata,
    input  wire [1:0]  rresp,
    input  wire        rvalid,
    output reg         rready = 0
);
    integer    seed = SEED, errors = 0, n_w = 0, n_r = 0, k, i;
    integer    wait_max = 0, wait_c;                // clocks from VALID to the address handshake
    reg [7:0]  mem [0:63];

    task automatic gap(input integer maxc); integer c; begin c = {$random(seed)} % (maxc + 1); repeat (c) @(posedge clk); end endtask

    task write_one;
        reg [31:0] a, d; reg [3:0] s; reg [1:0] order; reg aw_done, w_done;
        begin
            a = BASE + 4 * ({$random(seed)} % 16); d = $random(seed); s = $random(seed);
            order = {$random(seed)} % 3;
            @(negedge clk);
            aw_done = 0; w_done = 0; wait_c = 0;
            if (order == 2'd1) begin wdata = d; wstrb = s; wvalid = 1; end
            else if (order == 2'd2) begin awaddr = a; awvalid = 1; end
            else begin awaddr = a; wdata = d; wstrb = s; awvalid = 1; wvalid = 1; end
            while (!(aw_done && w_done)) begin
                @(posedge clk);
                if (awvalid && awready) aw_done = 1;
                if (wvalid && wready)   w_done = 1;
                if (!aw_done) wait_c = wait_c + 1;
                @(negedge clk);
                if (aw_done) awvalid = 0;
                if (w_done)  wvalid = 0;
                if (!aw_done && !awvalid) begin
                    if ({$random(seed)} % 3 == 0) begin awaddr = a; awvalid = 1; end
                    else awaddr = $random(seed);
                end
                if (!w_done && !wvalid && ({$random(seed)} % 3 == 0)) begin wdata = d; wstrb = s; wvalid = 1; end
            end
            if (wait_c > wait_max) wait_max = wait_c;
            gap(3);
            @(negedge clk); bready = 1;
            @(posedge clk); while (!bvalid) @(posedge clk);
            if (bresp !== 2'b00) begin errors = errors + 1; $display("ERROR %0s: BRESP %b at %h", NAME, bresp, a); end
            @(negedge clk); bready = 0;
            awaddr = $random(seed); wdata = $random(seed); wstrb = $random(seed);
            for (k = 0; k < 4; k = k + 1) if (s[k]) mem[{a[5:2], k[1:0]}] = d[8*k +: 8];
            n_w = n_w + 1;
        end
    endtask

    task read_one;
        reg [31:0] a, e;
        begin
            a = BASE + 4 * ({$random(seed)} % 16);
            @(negedge clk); araddr = a; arvalid = 1; wait_c = 0;
            @(posedge clk); while (!arready) begin wait_c = wait_c + 1; @(posedge clk); end
            if (wait_c > wait_max) wait_max = wait_c;
            @(negedge clk); arvalid = 0; araddr = $random(seed);
            gap(3);
            @(negedge clk); rready = 1;
            @(posedge clk); while (!rvalid) @(posedge clk);
            e = {mem[{a[5:2], 2'd3}], mem[{a[5:2], 2'd2}], mem[{a[5:2], 2'd1}], mem[{a[5:2], 2'd0}]};
            if (rresp !== 2'b00 || rdata !== e) begin
                errors = errors + 1;
                if (errors < 8) $display("ERROR %0s: read %h = %h %b, expected %h", NAME, a, rdata, rresp, e);
            end
            @(negedge clk); rready = 0;
            n_r = n_r + 1;
        end
    endtask

    initial begin
        for (i = 0; i < 64; i = i + 1) mem[i] = 8'h00;
        wait (start === 1'b1);
        for (i = 0; i < N; i = i + 1) begin
            if ({$random(seed)} % 2) write_one; else read_one;
            gap(GAP);
        end
        done = 1'b1;
    end
endmodule
