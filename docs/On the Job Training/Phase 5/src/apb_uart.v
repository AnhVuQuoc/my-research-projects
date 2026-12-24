// =============================================================================
// File        : apb_uart.v
// Module      : apb_uart
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : The Phase 4 UART peripheral (uart8_cpu_if: THR, RX buffer,
//               sticky error flags, level interrupt) as an APB slave.
//               The course apb_uart wraps the bare uart_tx/uart_rx; here the
//               whole P4 register block is kept, only its port changes.
//   Registers (one 32-bit word each, offset from 0xF0 = paddr[3:2]):
//     0xF0 TXDATA  W   byte into the THR
//     0xF4 STATUS  R   [0] TX_FULL [1] RX_VALID [2] TX_ACTIVE [3] RX_OVR
//                      [4] FRAME_ERR [5] TX_OVR;  W: write 1 clears bit 3/4/5
//     0xF8 RXDATA  R   received byte, the read clears RX_VALID
//     0xFC IRQ_EN  R/W [0] RX_VALID [1] THR empty [2] any error flag
//   The P4 block expects one access per LD/ST in a single clock (cs). On APB a
//   transfer completes in the ACCESS clock where PSEL & PENABLE & PREADY, so
//   cs is exactly that clock: the RXDATA read side effect happens once.
//   `define APB_WAIT (Experiment 2): PREADY stays 0 for 2 extra clocks.
// Ports       : APB slave (psel, penable, pwrite, paddr, pwdata -> prdata,
//               pready, pslverr); irq (level); uart_rx in; uart_tx out
// =============================================================================
`default_nettype none

module apb_uart #(
    parameter CLKS_PER_BIT = 868                    // 100 MHz / 115200 baud
) (
    input  wire        clk,
    input  wire        rst_n,
    // APB slave
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] paddr,                       // only [3:2] is used
    input  wire [31:0] pwdata,                      // only [7:0] is used
    input  wire [3:0]  pstrb,                       // only [0] is used (rev 2)
    /* verilator lint_on UNUSEDSIGNAL */
    output wire [31:0] prdata,
    output wire        pready,
    output wire        pslverr,
    // interrupt and serial pins
    output wire        irq,
    input  wire        uart_rx,
    output wire        uart_tx
);

    // ---------------- wait states (Experiment 2) ----------------
`ifdef APB_WAIT
    reg [1:0] wait_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)                           wait_cnt <= 2'd0;
        else if (psel && penable && !pready)  wait_cnt <= wait_cnt + 2'd1;
        else                                  wait_cnt <= 2'd0;
    end
    assign pready = (wait_cnt == 2'd2);
`else
    assign pready = 1'b1;
`endif
    // Rev 2 (P5 review), the same rule as apb_gpio: every register is byte lane 0
    // of its word. A write that does not enable lane 0 (PSTRB[0] = 0, e.g. a
    // byte store to 0xF1) is refused with PSLVERR and has no effect, instead of
    // silently writing the lane-0 byte (rev 1 ignored PSTRB).
    wire       bad_lane = pwrite && !pstrb[0];
    assign pslverr = psel && penable && pready && bad_lane;

    wire       access = psel && penable && pready && !bad_lane;   // completes now, legal
    wire [7:0] rdata8;

    uart8_cpu_if #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_uart (
        .clk     (clk),
        .rst_n   (rst_n),
        .cs      (access),
        .we      (pwrite),
        .addr    ({2'b00, paddr[3:2]}),             // word number = P4 register number
        .wdata   (pwdata[7:0]),
        .rdata   (rdata8),
        .irq     (irq),
        .uart_rx (uart_rx),
        .uart_tx (uart_tx)
    );

    assign prdata = {24'h0, rdata8};

endmodule

`default_nettype wire
