// =============================================================================
// File        : amba_checker.v
// Modules     : axil_checker, apb_checker (testbench only, not synthesized)
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519). Rules 1 to 5 and the counters follow
//               the P5 Lab Manual, Part I (course reference). P5 additions are
//               marked [P5].
// Job         : Passive monitors. They only watch the bus and never drive it.
//   axil_checker : one AXI4-Lite interface
//     rule 0 [P5] after reset no VALID or READY is X or Z
//     rule 1 a VALID that went high stays high until its READY
//     rule 2 while VALID = 1 and READY = 0 the payload does not change
//     rule 3 a B response only after AW and W were accepted, an R response
//            only after AR was accepted
//     [P5] counts SLVERR and DECERR separately, and the busy clocks: from
//          the first VALID of a transfer to its response handshake. Busy
//          clocks / transfers = average latency seen on this interface.
//   apb_checker : the APB bus
//     rule 4 PENABLE rises only after one SETUP clock (PSEL = 1, PENABLE = 0)
//     rule 5 PADDR, PWRITE, PWDATA stay stable from SETUP to the end of ACCESS
//     rule 6 [P5] PSEL and PENABLE stay 1 while PREADY = 0 (no abandoned
//            access), and PENABLE falls after the transfer completes
//     [P5] counts PSLVERR answers
//   Rev 2 (P5 review) adds:
//     axil rule 0b  no X or Z on the payload while its VALID = 1: AWADDR, WSTRB,
//                   the WDATA bytes that WSTRB enables, ARADDR, BRESP, RRESP
//                   (RDATA is not checked: the RAM returns X in byte lanes never
//                   written, and the checker does not know which lane is used)
//     apb  rule 7   the PSELx are one-hot (at most one slave selected)
//     apb  rule 8   PSTRB stable from SETUP to the end of ACCESS, and 0 on reads
//     apb  rule 0b  no X or Z on PADDR, PWRITE, PSTRB while PSEL = 1
//   Every broken rule prints "PROTOCOL ERROR" with the time and adds 1 to errors.
// Ports       : the signals of one interface (inputs only); NAME is printed
// =============================================================================
`timescale 1ns / 1ps

module axil_checker #(
    parameter NAME = "AXI"
) (
    input wire        clk,
    input wire        rst_n,
    input wire [31:0] awaddr, input wire awvalid, input wire awready,
    input wire [31:0] wdata,  input wire [3:0] wstrb, input wire wvalid, input wire wready,
    input wire [1:0]  bresp,  input wire bvalid, input wire bready,
    input wire [31:0] araddr, input wire arvalid, input wire arready,
    input wire [31:0] rdata,  input wire [1:0] rresp, input wire rvalid, input wire rready
);
    integer errors = 0, n_aw = 0, n_w = 0, n_b = 0, n_ar = 0, n_r = 0;
    integer n_slverr = 0, n_decerr = 0, n_busy = 0;
    reg        p_awvalid = 0, p_awready = 0, p_wvalid = 0, p_wready = 0, p_arvalid = 0, p_arready = 0;
    reg        p_bvalid = 0, p_bready = 0, p_rvalid = 0, p_rready = 0;
    reg [31:0] p_awaddr = 0, p_wdata = 0, p_araddr = 0, p_rdata = 0;
    reg [3:0]  p_wstrb = 0;
    reg [1:0]  p_bresp = 0, p_rresp = 0;

    task fail(input [8*48-1:0] msg);
        begin
            $display("[%0t] PROTOCOL ERROR (%0s): %0s", $time, NAME, msg);
            errors = errors + 1;
        end
    endtask

    task count_resp(input [1:0] r);
        begin
            if (r == 2'b10) n_slverr = n_slverr + 1;
            if (r == 2'b11) n_decerr = n_decerr + 1;
        end
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            // rule 0 [P5]: handshake wires are never X or Z
            if (^{awvalid, awready, wvalid, wready, bvalid, bready, arvalid, arready, rvalid, rready} === 1'bx)
                fail("X or Z on a VALID or READY");
            // rule 0b (rev 2): payload known while VALID
            if (awvalid === 1'b1 && ^awaddr === 1'bx) fail("X on AWADDR with AWVALID");
            if (wvalid  === 1'b1 && (^wstrb === 1'bx ||
                (wstrb[0] && ^wdata[7:0]   === 1'bx) || (wstrb[1] && ^wdata[15:8]  === 1'bx) ||
                (wstrb[2] && ^wdata[23:16] === 1'bx) || (wstrb[3] && ^wdata[31:24] === 1'bx)))
                fail("X on WSTRB or on an enabled WDATA byte");
            if (arvalid === 1'b1 && ^araddr === 1'bx) fail("X on ARADDR with ARVALID");
            if (bvalid  === 1'b1 && ^bresp  === 1'bx) fail("X on BRESP with BVALID");
            if (rvalid  === 1'b1 && ^rresp  === 1'bx) fail("X on RRESP with RVALID");
            // rule 1: VALID must not drop before READY
            if (p_awvalid && !p_awready && !awvalid) fail("AWVALID dropped before AWREADY");
            if (p_wvalid  && !p_wready  && !wvalid)  fail("WVALID dropped before WREADY");
            if (p_arvalid && !p_arready && !arvalid) fail("ARVALID dropped before ARREADY");
            if (p_bvalid  && !p_bready  && !bvalid)  fail("BVALID dropped before BREADY");
            if (p_rvalid  && !p_rready  && !rvalid)  fail("RVALID dropped before RREADY");
            // rule 2: payload stable while waiting
            if (p_awvalid && !p_awready && (awaddr !== p_awaddr))                       fail("AWADDR changed while waiting");
            if (p_wvalid  && !p_wready  && ((wdata !== p_wdata) || (wstrb !== p_wstrb))) fail("WDATA/WSTRB changed while waiting");
            if (p_arvalid && !p_arready && (araddr !== p_araddr))                       fail("ARADDR changed while waiting");
            if (p_bvalid  && !p_bready  && (bresp !== p_bresp))                         fail("BRESP changed while waiting");
            if (p_rvalid  && !p_rready  && ((rdata !== p_rdata) || (rresp !== p_rresp))) fail("RDATA/RRESP changed while waiting");
            // [P5] busy: a request is valid, or accepted and waiting for its response
            if (awvalid || wvalid || arvalid || bvalid || rvalid || (n_aw > n_b) || (n_ar > n_r))
                n_busy = n_busy + 1;
            // handshakes and rule 3
            if (awvalid && awready) n_aw = n_aw + 1;
            if (wvalid  && wready)  n_w  = n_w  + 1;
            if (arvalid && arready) n_ar = n_ar + 1;
            if (bvalid && bready) begin
                n_b = n_b + 1;
                if (n_b > n_aw || n_b > n_w) fail("B response before AW and W");
                count_resp(bresp);
            end
            if (rvalid && rready) begin
                n_r = n_r + 1;
                if (n_r > n_ar) fail("R response before AR");
                count_resp(rresp);
            end
        end
        p_awvalid <= awvalid; p_awready <= awready; p_awaddr <= awaddr;
        p_wvalid  <= wvalid;  p_wready  <= wready;  p_wdata  <= wdata;  p_wstrb <= wstrb;
        p_arvalid <= arvalid; p_arready <= arready; p_araddr <= araddr;
        p_bvalid  <= bvalid;  p_bready  <= bready;  p_bresp  <= bresp;
        p_rvalid  <= rvalid;  p_rready  <= rready;  p_rdata  <= rdata;  p_rresp <= rresp;
    end

    task report;
        $display("%-9s check: %0d writes, %0d reads, %0d SLVERR, %0d DECERR, %0d busy clocks (%0d.%01d per transfer), %0d protocol errors",
                 NAME, n_b, n_r, n_slverr, n_decerr, n_busy,
                 (n_b + n_r) ? n_busy / (n_b + n_r) : 0, (n_b + n_r) ? (n_busy * 10 / (n_b + n_r)) % 10 : 0, errors);
    endtask
endmodule


module apb_checker #(
    parameter NAME = "APB",
    parameter NS   = 2              // number of APB slaves
) (
    input wire        clk,
    input wire        rst_n,
    input wire [NS-1:0] psel_vec,   // every PSELx (rev 2: one-hot check)
    input wire [3:0]  pstrb,        // rev 2
    input wire        psel,         // OR of all PSELx
    input wire        penable,
    input wire        pwrite,
    input wire [31:0] paddr,
    input wire [31:0] pwdata,
    input wire        pready,       // PREADY of the selected slave
    input wire        pslverr       // PSLVERR of the selected slave
);
    integer errors = 0, n_xfer = 0, n_wait = 0, n_slverr = 0;
    reg        p_psel = 0, p_penable = 0, p_pwrite = 0, p_pready = 0;
    reg [31:0] p_paddr = 0, p_pwdata = 0;
    reg [3:0]  p_pstrb = 0;

    task fail(input [8*48-1:0] msg);
        begin
            $display("[%0t] PROTOCOL ERROR (%0s): %0s", $time, NAME, msg);
            errors = errors + 1;
        end
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            if (^{psel, penable} === 1'bx) fail("X or Z on PSEL or PENABLE");
            // rule 4: ACCESS must follow exactly one SETUP clock
            if (penable && !psel) fail("PENABLE without PSEL");
            if (penable && !p_penable && !(p_psel && !p_penable)) fail("PENABLE without SETUP");
            // rule 5: stable from SETUP to the end of ACCESS
            if (psel && p_psel && !(p_penable && p_pready) &&
                ((paddr !== p_paddr) || (pwrite !== p_pwrite) || (pwrite && (pwdata !== p_pwdata))))
                fail("PADDR/PWRITE/PWDATA changed");
            // rule 6 [P5]: a waiting ACCESS is not abandoned, and it ends after PREADY
            if (p_psel && p_penable && !p_pready && !(psel && penable)) fail("ACCESS abandoned before PREADY");
            if (p_psel && p_penable &&  p_pready && penable)            fail("PENABLE still 1 after the transfer");
            // rule 7 (rev 2): one slave at a time
            if ((psel_vec & (psel_vec - 1'b1)) != 0) fail("more than one PSEL");
            // rule 8 (rev 2): PSTRB stable, and 0 on reads
            if (psel && p_psel && !(p_penable && p_pready) && (pstrb !== p_pstrb)) fail("PSTRB changed");
            if (psel && !pwrite && pstrb !== 4'h0) fail("PSTRB not 0 on a read");
            // rule 0b (rev 2)
            if (psel && (^{paddr, pwrite, pstrb} === 1'bx)) fail("X on PADDR, PWRITE or PSTRB");
            if (psel && penable && pready) begin
                n_xfer = n_xfer + 1;
                if (pslverr) n_slverr = n_slverr + 1;
            end
            if (psel && penable && !pready) n_wait = n_wait + 1;
        end
        p_psel  <= psel;  p_penable <= penable; p_pwrite <= pwrite; p_pready <= pready;
        p_paddr <= paddr; p_pwdata  <= pwdata; p_pstrb <= pstrb;
    end

    task report;
        $display("%-9s check: %0d transfers, %0d PSLVERR, %0d wait clocks, %0d protocol errors",
                 NAME, n_xfer, n_slverr, n_wait, errors);
    endtask
endmodule
