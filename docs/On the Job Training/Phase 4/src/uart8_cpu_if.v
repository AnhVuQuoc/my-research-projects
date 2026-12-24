// =============================================================================
// File        : uart8_cpu_if.v
// Module      : uart8_cpu_if
// Project     : Phase 4, RISC-8 + UART ASIC (sky130)
// Author      : Vu Quoc Anh (SE203519)
// Job         : UART peripheral on the CPU I/O page (0xF0..0xFF): uart_tx and
//               uart_rx, a 1-byte TX holding register (THR), a 1-byte RX
//               buffer, sticky error flags and a level interrupt.
//
//   addr  name      access  bits
//   0x0   TXDATA    W       byte into THR (dropped and TX_OVR = 1 if THR full)
//   0x1   STATUS    R       [0] TX_FULL   THR holds a byte (= "TX busy" of the
//                                         course map: do not write TXDATA now)
//                           [1] RX_VALID  RXDATA holds an unread byte
//                           [2] TX_ACTIVE THR full or a frame on the wire
//                           [3] RX_OVR    sticky: a byte arrived while RX_VALID
//                                         was 1 (the new byte is lost)
//                           [4] FRAME_ERR sticky: a stop bit was 0
//                           [5] TX_OVR    sticky: TXDATA written while TX_FULL
//                     W       write 1 to bit 3 / 4 / 5 clears that flag (W1C)
//   0x2   RXDATA    R       received byte; the read clears RX_VALID
//   0x3   IRQ_EN    R/W     [0] RX_VALID  [1] THR empty  [2] any error flag
//   others          R       0
//
//   irq = (IRQ_EN[0] & RX_VALID) | (IRQ_EN[1] & ~TX_FULL)
//       | (IRQ_EN[2] & (RX_OVR | FRAME_ERR | TX_OVR))          (level)
//
//   TX path: the THR feeds uart_tx as soon as it is idle (tx_start). With the
//   THR the CPU can queue the next byte while the current one is sent, so
//   frames go out back to back (the course design needed one poll per frame).
//
// P4 fixes    : F2 RX overrun flag, F3 framing-error flag, F4 TX holding
//               register (the reference ignored a write while busy), U1 RX
//               interrupt. Compatible with the course map: firmware that polls
//               STATUS[0] before writing TXDATA and STATUS[1] before reading
//               RXDATA works unchanged.
// Parameter   : CLKS_PER_BIT  clocks per UART bit
// Ports       :
//   clk, rst_n        in   clock, active-low reset (synchronized)
//   cs                in   1 = CPU access this clock (exactly 1 clock per LD/ST)
//   we                in   1 = store, 0 = load
//   addr  [3:0]       in   register number
//   wdata [7:0]       in   store data
//   rdata [7:0]       out  load data, combinational
//   irq               out  interrupt request to the CPU (level)
//   uart_rx           in   serial input (asynchronous)
//   uart_tx           out  serial output
// =============================================================================
`timescale 1ns / 1ps
`default_nettype none

module uart8_cpu_if #(
    parameter CLKS_PER_BIT = 1736
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       cs,
    input  wire       we,
    input  wire [3:0] addr,
    input  wire [7:0] wdata,
    output reg  [7:0] rdata,
    output wire       irq,
    input  wire       uart_rx,
    output wire       uart_tx
);

    // ---- access decode ----------------------------------------------------------
    wire wr_txdata = cs &  we & (addr == 4'h0);
    wire wr_status = cs &  we & (addr == 4'h1);
    wire rd_rxdata = cs & ~we & (addr == 4'h2);
    wire wr_irqen  = cs &  we & (addr == 4'h3);

    // ---- TX: holding register in front of the shifter -----------------------
    reg  [7:0] thr;
    reg        thr_full;
    wire       tx_busy;
    wire       tx_start = thr_full & ~tx_busy;           // shifter idle: take the THR
    wire       thr_take = wr_txdata & (~thr_full | tx_start);

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk   (clk),
        .rst_n (rst_n),
        .start (tx_start),
        .data  (thr),
        .tx    (uart_tx),
        .busy  (tx_busy)
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            thr      <= 8'h00;
            thr_full <= 1'b0;
        end
        else if (thr_take) begin                          // new byte (maybe while the old one leaves)
            thr      <= wdata;
            thr_full <= 1'b1;
        end
        else if (tx_start)
            thr_full <= 1'b0;
    end

    // ---- RX: 1-byte buffer -------------------------------------------------------
    wire [7:0] rx_byte;
    wire       rx_done, rx_ferr;
    reg  [7:0] rx_buf;
    reg        rx_valid;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk   (clk),
        .rst_n (rst_n),
        .rx    (uart_rx),
        .data  (rx_byte),
        .done  (rx_done),
        .ferr  (rx_ferr)
    );

    wire rx_room = ~rx_valid | rd_rxdata;                 // buffer empty, or emptied this clock
    wire rx_lost = rx_done & ~rx_room;                    // overrun: keep the old byte

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_buf   <= 8'h00;
            rx_valid <= 1'b0;
        end
        else if (rx_done & rx_room) begin
            rx_buf   <= rx_byte;
            rx_valid <= 1'b1;
        end
        else if (rd_rxdata)
            rx_valid <= 1'b0;
    end

    // ---- sticky error flags (set wins over a W1C in the same clock) ---------
    reg rx_ovr, frame_err, tx_ovr;
    wire tx_lost = wr_txdata & ~thr_take;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_ovr    <= 1'b0;
            frame_err <= 1'b0;
            tx_ovr    <= 1'b0;
        end
        else begin
            rx_ovr    <= rx_lost | (rx_ovr    & ~(wr_status & wdata[3]));
            frame_err <= rx_ferr | (frame_err & ~(wr_status & wdata[4]));
            tx_ovr    <= tx_lost | (tx_ovr    & ~(wr_status & wdata[5]));
        end
    end

    // ---- interrupt enable and request ---------------------------------------
    reg [2:0] irq_en;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            irq_en <= 3'b000;
        else if (wr_irqen)
            irq_en <= wdata[2:0];
    end

    wire any_err = rx_ovr | frame_err | tx_ovr;
    assign irq = (irq_en[0] & rx_valid) | (irq_en[1] & ~thr_full) | (irq_en[2] & any_err);

    // ---- read MUX ------------------------------------------------------------------
    wire tx_active = thr_full | tx_busy;

    always @(*) begin
        case (addr)
            4'h1:    rdata = {2'b00, tx_ovr, frame_err, rx_ovr, tx_active, rx_valid, thr_full};
            4'h2:    rdata = rx_buf;
            4'h3:    rdata = {5'b00000, irq_en};
            default: rdata = 8'h00;
        endcase
    end

endmodule

`default_nettype wire
