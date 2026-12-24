// =============================================================================
// File        : p5_pynq_core.v
// Module      : p5_pynq_core
// Project     : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
// Author      : Vu Quoc Anh (SE203519)
// Job         : The P5 SoC on the PYNQ-Z2 board, as one block for the Vivado
//               block design (module reference). The ARM (PS) reaches it as an
//               AXI4-Lite slave from Python. Around the unchanged risc8_soc:
//     * program RAM 256 x 16 (instead of the ASIC case ROM): starts with
//       firmware.mem, the host can rewrite it while the SoC is held in reset
//     * analog front end EMULATOR for the SAR ADC (the board has no 8-bit
//       DAC + comparator): sample and hold, ideal DAC, comparator, on
//       12-bit voltage codes (4096 = VREF = 3.3 V):
//         ch0 = VIN0 register, ch1 = VIN1 register,
//         ch2 = pwm_out through a digital RC low-pass filter (loopback),
//         ch3 = triangle wave generator
//     * virtual UART: a host TX FIFO feeds a uart_tx whose line goes to the
//       SoC uart_rx; the SoC uart_tx is decoded by a uart_rx into a 512-byte
//       RX FIFO the host reads. The SoC UART pins also go to PMOD JA, so a
//       USB-UART adapter can be used instead (CTRL.RX_SRC).
//     * performance counters (cycles, retired, freeze, stall, flush, sleep,
//       irq edges) and a PWM duty meter
//     * board I/O: SW1..0 = ADC channel, BTN0 = DECERR demo, BTN1 = SLVERR
//       demo, BTN3 = SoC reset; LD3..0 = ADC code bits 7..4; LD4 blue = PWM;
//       LD5 red = bus_err, green = heartbeat, blue = interrupt activity
//   Host register map (byte offset from the base address, 32-bit words):
//     0x000 ID        R   0x50350001
//     0x004 CTRL      RW  [0] RUN (1 = SoC out of reset)  [1] RX_SRC (1 = PMOD)
//                         [2] GPIO_OVR (gpio_in from GPIO_HOST)  [3] PERF_CLR (W, pulse)
//     0x008 STATUS    R   [0] halted [1] bus_err [2] irq_out [3] pwm_out
//                         [15:8] gpio_out [23:16] gpio_in (as the SoC sees it) [31:24] PC
//     0x00C GPIO_HOST RW  [7:0] gpio_in value when GPIO_OVR = 1
//     0x010 VIN0      RW  [11:0] channel 0 voltage code (V = code / 4096 x 3.3)
//     0x014 VIN1      RW  [11:0] channel 1 voltage code
//     0x018 TRI_DIV   RW  [15:0] triangle (ch3): one step every TRI_DIV + 1 clocks
//     0x01C RC_SHIFT  RW  [3:0]  ch2 filter: tau = 2^RC_SHIFT clocks
//     0x020 VIN2      R   [11:0] ch2 (filtered PWM) now;  [27:16] ch3 now
//     0x024 UART_TX   W   [7:0] byte into the host TX FIFO (16 deep)
//     0x028 UART_RX   R   [8] valid, [7:0] byte (the read pops the RX FIFO)
//     0x02C UART_STAT R   [0] TX FIFO full [1] TX FIFO empty and line idle
//                         [2] RX overflow (sticky, cleared by PERF_CLR) [25:16] RX count
//     0x030 PWM_HIGH  R   clocks with pwm_out = 1 in the last 65536 clocks
//     0x034 CYCLES    R   clocks with the SoC running
//     0x038 RETIRED   R   instructions retired
//     0x03C FREEZE    R   clocks frozen by a bus transfer
//     0x040 STALL     R   load-use / flag hazard stall clocks
//     0x044 FLUSH     R   clocks lost to taken branches and redirects
//     0x048 SLEEP     R   clocks asleep (WFI)
//     0x04C IRQS      R   rising edges of irq_out
//     0x050 BUSERR    R   clocks with bus_err = 1 (0 = never)
//     0x400..0x7FC IMEM RW [15:0] program word (address / 4); write with RUN = 0
//   Rev 2 (P5 review):
//     * SoC reset: BTN3 is synchronized and debounced (about 10 ms), then
//       combined with CTRL.RUN in a FLIP-FLOP; only that flip-flop (cleared by
//       aresetn) drives the asynchronous input of reset_sync. Rev 1 drove it
//       from a LUT (aresetn & RUN & ~btn[3], btn not synchronized): a glitch
//       could reset the SoC, and Vivado flags a LUT driving an async reset.
//     * WSTRB is honored on every host register (byte enables).
//     * IMEM writes are accepted only while the SoC is in reset; a write while
//       it runs is refused with BRESP = SLVERR (rev 1: comment only).
// Parameter   : CLKS_PER_BIT (868 = 115200 baud at FCLK0 = 100 MHz)
// =============================================================================
`default_nettype none

module p5_pynq_core #(
    parameter CLKS_PER_BIT = 868,
    parameter MEM_FILE     = "firmware.mem",
    parameter DB_BITS      = 20             // BTN3 debounce: 2^DB_BITS clocks (testbench: 4)
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET aresetn" *)
    input  wire        aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        aresetn,
    // ---- AXI4-Lite slave (from the PS M_AXI_GP0 through the interconnect) ----
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWADDR" *)
    (* X_INTERFACE_PARAMETER = "PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12" *)
    input  wire [11:0] s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWPROT" *)
    input  wire [2:0]  s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWVALID" *)
    input  wire        s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWREADY" *)
    output wire        s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WDATA" *)
    input  wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WSTRB" *)
    input  wire [3:0]  s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WVALID" *)
    input  wire        s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WREADY" *)
    output wire        s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BRESP" *)
    output wire [1:0]  s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BVALID" *)
    output reg         s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BREADY" *)
    input  wire        s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARADDR" *)
    input  wire [11:0] s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARPROT" *)
    input  wire [2:0]  s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARVALID" *)
    input  wire        s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARREADY" *)
    output wire        s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RDATA" *)
    output reg  [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RRESP" *)
    output wire [1:0]  s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RVALID" *)
    output reg         s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RREADY" *)
    input  wire        s_axi_rready,
    // ---- PYNQ-Z2 board ----
    input  wire [1:0]  sw,
    input  wire [3:0]  btn,
    output wire [3:0]  led,
    output wire        led4_r, output wire led4_g, output wire led4_b,
    output wire        led5_r, output wire led5_g, output wire led5_b,
    output wire        ja_uart_tx,      // PMOD JA1: SoC TX  -> adapter RX
    input  wire        ja_uart_rx,      // PMOD JA2: adapter TX -> SoC RX
    output wire        ja_pwm,          // PMOD JA3: pwm_out (scope)
    output wire        ja_sample        // PMOD JA4: adc_sample (scope)
);
    wire clk = aclk;

    // =========================================================================
    // Host registers
    // =========================================================================
    reg        ctrl_run, ctrl_rx_src, ctrl_gpio_ovr;
    reg  [7:0] gpio_host;
    reg [11:0] vin0, vin1;
    reg [15:0] tri_div;
    reg  [3:0] rc_shift;
    reg        perf_clr;

    // ---- AXI4-Lite write: AW and W together, one at a time ----
    wire        wr_go   = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    wire [9:0]  wr_word = s_axi_awaddr[11:2];
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;
    reg  [1:0]  bresp_q;
    assign s_axi_bresp   = bresp_q;
    /* verilator lint_off SYNCASYNCNET */
    wire        soc_rst_n;                          // SoC reset (sync); also "SoC running"
    /* verilator lint_on SYNCASYNCNET */
    wire        imem_hit = wr_go && wr_word[8];                                     // 0x400..0x7FC
    wire        imem_we  = imem_hit && !soc_rst_n && s_axi_wstrb[0] && s_axi_wstrb[1];
    wire        imem_bad = imem_hit && soc_rst_n;                                   // rev 2: SoC running
    // byte-enable merge for the host registers (rev 2)
    function [31:0] wmerge(input [31:0] old_v, input [31:0] new_v, input [3:0] strb);
        integer k;
        begin
            for (k = 0; k < 4; k = k + 1) wmerge[8*k +: 8] = strb[k] ? new_v[8*k +: 8] : old_v[8*k +: 8];
        end
    endfunction
    /* verilator lint_off UNUSEDSIGNAL */          // upper bytes of the merges are not stored
    wire [31:0] wd_ctrl = wmerge({28'h0, 1'b0, ctrl_gpio_ovr, ctrl_rx_src, ctrl_run}, s_axi_wdata, s_axi_wstrb);
    wire [31:0] wd_ghst = wmerge({24'h0, gpio_host}, s_axi_wdata, s_axi_wstrb);
    wire [31:0] wd_vin0 = wmerge({20'h0, vin0},      s_axi_wdata, s_axi_wstrb);
    wire [31:0] wd_vin1 = wmerge({20'h0, vin1},      s_axi_wdata, s_axi_wstrb);
    wire [31:0] wd_tdiv = wmerge({16'h0, tri_div},   s_axi_wdata, s_axi_wstrb);
    wire [31:0] wd_rcsh = wmerge({28'h0, rc_shift},  s_axi_wdata, s_axi_wstrb);
    /* verilator lint_on UNUSEDSIGNAL */
    wire        utx_push = wr_go && (wr_word == 10'h009) && s_axi_wstrb[0];

    // ---- AXI4-Lite read ----
    wire        rd_go   = s_axi_arvalid && !s_axi_rvalid;
    wire [9:0]  rd_word = s_axi_araddr[11:2];
    assign s_axi_arready = rd_go;
    assign s_axi_rresp   = 2'b00;
    /* verilator lint_off UNUSEDSIGNAL */
    wire [5:0]  unused_prot = {s_axi_awprot, s_axi_arprot};
    wire        unused_bits = &{1'b0, s_axi_awaddr[1:0], s_axi_araddr[1:0],     // word access only
                                s_axi_wdata[31:16], s_axi_wstrb[3:2], btn[2],   // 16-bit IMEM, BTN2 free
                                rc_step[25:24]};                                // sign bits of the step
    /* verilator lint_on UNUSEDSIGNAL */

    // =========================================================================
    // Program RAM (256 x 16): read by the PC (combinational, as the ROM),
    // written and read back by the host
    // =========================================================================
    reg  [15:0] imem [0:255];
    initial $readmemh(MEM_FILE, imem);
    wire [7:0]  pc;
    wire [15:0] instr = imem[pc];
    always @(posedge clk) if (imem_we) imem[wr_word[7:0]] <= s_axi_wdata[15:0];

    // =========================================================================
    // The SoC (unchanged risc8_soc) with its reset synchronizer
    // =========================================================================
    // ---- rev 2: glitch-free SoC reset request ----
    reg  [1:0]  btn3_sync;                          // 2 flip-flop synchronizer
    reg  [DB_BITS-1:0] btn3_cnt;                    // debounce: 2^20 clocks = 10.5 ms at 100 MHz
    reg         btn3_db, soc_run_q;
    always @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            btn3_sync <= 2'b00; btn3_cnt <= {DB_BITS{1'b0}}; btn3_db <= 1'b0; soc_run_q <= 1'b0;
        end else begin
            btn3_sync <= {btn3_sync[0], btn[3]};
            if (btn3_sync[1] == btn3_db)  btn3_cnt <= {DB_BITS{1'b0}};
            else if (&btn3_cnt)           begin btn3_db <= btn3_sync[1]; btn3_cnt <= {DB_BITS{1'b0}}; end
            else                          btn3_cnt <= btn3_cnt + 1'b1;
            soc_run_q <= ctrl_run & ~btn3_db;       // a flip-flop, not a LUT, feeds reset_sync
        end
    end
    wire       uart_to_soc, soc_uart_tx;
    wire [7:0] gpio_out, adc_dac;
    wire [7:0] gpio_in = ctrl_gpio_ovr ? gpio_host : {2'b00, btn[1], btn[0], 2'b00, sw[1], sw[0]};
    wire [1:0] adc_ch;
    wire       pwm_out, adc_sample, adc_cmp, irq_out, bus_err, halted;
    wire       d_retire, d_freeze, d_stall, d_flush, d_sleep;

    reset_sync u_rst (.clk (clk), .rst_n (soc_run_q), .rst_n_sync (soc_rst_n));

    risc8_soc #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_soc (
        .clk (clk), .rst_n (soc_rst_n),
        .imem_addr (pc), .imem_data (instr),
        .uart_rx (uart_to_soc), .uart_tx (soc_uart_tx),
        .gpio_out (gpio_out), .gpio_in (gpio_in),
        .pwm_out (pwm_out),
        .adc_sample (adc_sample), .adc_ch (adc_ch), .adc_dac (adc_dac), .adc_cmp (adc_cmp),
        .irq_out (irq_out), .bus_err (bus_err), .halted (halted),
        .dbg_retire (d_retire), .dbg_freeze (d_freeze), .dbg_stall (d_stall),
        .dbg_flush (d_flush), .dbg_sleep (d_sleep)
    );

    // =========================================================================
    // Analog front end emulator (12-bit voltage codes, 4096 = VREF)
    // =========================================================================
    reg  [23:0] rc;                       // RC filter state, 12.12 fixed point
    reg  [11:0] tri_v;
    reg         tri_up;
    reg  [15:0] tri_cnt;
    reg  [11:0] vhold;
    wire [24:0] rc_target = pwm_out ? {1'b0, 24'hFFF000} : 25'd0;
    wire signed [25:0] rc_err  = $signed({1'b0, rc_target}) - $signed({2'b00, rc});
    wire signed [25:0] rc_step = rc_err >>> rc_shift;
    reg  [11:0] vsel;
    always @(*) begin
        case (adc_ch)
            2'd0:    vsel = vin0;
            2'd1:    vsel = vin1;
            2'd2:    vsel = rc[23:12];
            default: vsel = tri_v;
        endcase
    end
    // comparator: combinational from two registers (vhold, adc_dac), so the
    // SoC sees it in the next clock, like a fast analog comparator
    assign adc_cmp = (vhold >= {adc_dac, 4'b0000});

    always @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            rc <= 24'd0; tri_v <= 12'd0; tri_up <= 1'b1; tri_cnt <= 16'd0; vhold <= 12'd0;
        end else begin
            rc <= rc + rc_step[23:0];
            if (adc_sample) vhold <= vsel;                       // sample and hold
            if (tri_cnt >= tri_div) begin
                tri_cnt <= 16'd0;
                if (tri_up) begin if (tri_v == 12'hFFF) tri_up <= 1'b0; else tri_v <= tri_v + 12'd1; end
                else        begin if (tri_v == 12'h000) tri_up <= 1'b1; else tri_v <= tri_v - 12'd1; end
            end else
                tri_cnt <= tri_cnt + 16'd1;
        end
    end

    // =========================================================================
    // Virtual UART: host TX FIFO -> uart_tx -> SoC; SoC -> uart_rx -> RX FIFO
    // =========================================================================
    reg  [7:0] txf [0:15];
    reg  [3:0] txf_wp, txf_rp;
    reg  [4:0] txf_n;
    wire       h_tx_line, h_tx_busy;
    wire       h_tx_start = (txf_n != 5'd0) && !h_tx_busy;
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_htx (
        .clk (clk), .rst_n (aresetn), .start (h_tx_start), .data (txf[txf_rp]),
        .tx (h_tx_line), .busy (h_tx_busy));
    assign uart_to_soc = ctrl_rx_src ? ja_uart_rx : h_tx_line;

    wire [7:0] h_rx_data;
    wire       h_rx_done;
    /* verilator lint_off UNUSEDSIGNAL */
    wire       h_rx_ferr;
    /* verilator lint_on UNUSEDSIGNAL */
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_hrx (
        .clk (clk), .rst_n (aresetn), .rx (soc_uart_tx),
        .data (h_rx_data), .done (h_rx_done), .ferr (h_rx_ferr));
    reg  [7:0] rxf [0:511];
    reg  [8:0] rxf_wp, rxf_rp;
    reg  [9:0] rxf_n;
    reg        rxf_ovr;
    wire       rx_pop = rd_go && (rd_word == 10'h00A) && (rxf_n != 10'd0);
    wire       rx_push = h_rx_done && (rxf_n != 10'd512);
    always @(posedge clk) if (rx_push) rxf[rxf_wp] <= h_rx_data;
    always @(posedge clk) if (utx_push && txf_n != 5'd16) txf[txf_wp] <= s_axi_wdata[7:0];

    // =========================================================================
    // Counters and meters
    // =========================================================================
    reg [31:0] c_cycles, c_retired, c_freeze, c_stall, c_flush, c_sleep, c_irqs, c_buserr;
    reg [16:0] pwm_acc, pwm_high;
    reg [15:0] pwm_win;
    reg        irq_q;
    reg [25:0] hb;                         // heartbeat
    reg [22:0] irq_stretch;
    wire       soc_on = soc_rst_n;

    // =========================================================================
    // One clocked block for all host-visible state
    // =========================================================================
    always @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            ctrl_run <= 1'b1; ctrl_rx_src <= 1'b0; ctrl_gpio_ovr <= 1'b0; perf_clr <= 1'b0;
            gpio_host <= 8'h00; vin0 <= 12'd1241; vin1 <= 12'd620; tri_div <= 16'd4095; rc_shift <= 4'd14;
            s_axi_bvalid <= 1'b0; s_axi_rvalid <= 1'b0; s_axi_rdata <= 32'h0; bresp_q <= 2'b00;
            txf_wp <= 4'd0; txf_rp <= 4'd0; txf_n <= 5'd0;
            rxf_wp <= 9'd0; rxf_rp <= 9'd0; rxf_n <= 10'd0; rxf_ovr <= 1'b0;
            c_cycles <= 0; c_retired <= 0; c_freeze <= 0; c_stall <= 0; c_flush <= 0;
            c_sleep <= 0; c_irqs <= 0; c_buserr <= 0;
            pwm_acc <= 0; pwm_high <= 0; pwm_win <= 0; irq_q <= 1'b0; hb <= 0; irq_stretch <= 0;
        end else begin
            // ---- writes ----
            perf_clr <= 1'b0;
            if (wr_go) begin
                s_axi_bvalid <= 1'b1;
                bresp_q      <= imem_bad ? 2'b10 : 2'b00;    // rev 2: IMEM locked while running
                case (wr_word)
                    10'h001: begin ctrl_run <= wd_ctrl[0]; ctrl_rx_src <= wd_ctrl[1];
                                   ctrl_gpio_ovr <= wd_ctrl[2]; perf_clr <= wd_ctrl[3]; end
                    10'h003: gpio_host <= wd_ghst[7:0];
                    10'h004: vin0      <= wd_vin0[11:0];
                    10'h005: vin1      <= wd_vin1[11:0];
                    10'h006: tri_div   <= wd_tdiv[15:0];
                    10'h007: rc_shift  <= wd_rcsh[3:0];
                    default: ;
                endcase
            end else if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
            // ---- reads ----
            if (rd_go) begin
                s_axi_rvalid <= 1'b1;
                if (rd_word[8])
                    s_axi_rdata <= {16'h0, imem[rd_word[7:0]]};
                else case (rd_word)
                    10'h000: s_axi_rdata <= 32'h5035_0001;
                    10'h001: s_axi_rdata <= {28'h0, 1'b0, ctrl_gpio_ovr, ctrl_rx_src, ctrl_run};
                    10'h002: s_axi_rdata <= {pc, gpio_in, gpio_out, 4'h0, pwm_out, irq_out, bus_err, halted};
                    10'h003: s_axi_rdata <= {24'h0, gpio_host};
                    10'h004: s_axi_rdata <= {20'h0, vin0};
                    10'h005: s_axi_rdata <= {20'h0, vin1};
                    10'h006: s_axi_rdata <= {16'h0, tri_div};
                    10'h007: s_axi_rdata <= {28'h0, rc_shift};
                    10'h008: s_axi_rdata <= {4'h0, tri_v, 4'h0, rc[23:12]};
                    10'h00A: s_axi_rdata <= {23'h0, (rxf_n != 10'd0), rxf[rxf_rp]};
                    10'h00B: s_axi_rdata <= {6'h0, rxf_n, 13'h0, rxf_ovr,
                                             (txf_n == 5'd0) && !h_tx_busy, (txf_n == 5'd16)};
                    10'h00C: s_axi_rdata <= {15'h0, pwm_high};
                    10'h00D: s_axi_rdata <= c_cycles;
                    10'h00E: s_axi_rdata <= c_retired;
                    10'h00F: s_axi_rdata <= c_freeze;
                    10'h010: s_axi_rdata <= c_stall;
                    10'h011: s_axi_rdata <= c_flush;
                    10'h012: s_axi_rdata <= c_sleep;
                    10'h013: s_axi_rdata <= c_irqs;
                    10'h014: s_axi_rdata <= c_buserr;
                    default: s_axi_rdata <= 32'h0;
                endcase
            end else if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
            // ---- host TX FIFO ----
            if (utx_push && txf_n != 5'd16) txf_wp <= txf_wp + 4'd1;
            if (h_tx_start)                 txf_rp <= txf_rp + 4'd1;
            txf_n <= txf_n + ((utx_push && txf_n != 5'd16) ? 5'd1 : 5'd0) - (h_tx_start ? 5'd1 : 5'd0);
            // ---- RX FIFO ----
            if (rx_push) rxf_wp <= rxf_wp + 9'd1;
            if (rx_pop)  rxf_rp <= rxf_rp + 9'd1;
            rxf_n <= rxf_n + (rx_push ? 10'd1 : 10'd0) - (rx_pop ? 10'd1 : 10'd0);
            if (h_rx_done && rxf_n == 10'd512) rxf_ovr <= 1'b1;
            if (perf_clr) rxf_ovr <= 1'b0;
            // ---- performance counters (while the SoC runs) ----
            irq_q <= irq_out;
            if (perf_clr) begin
                c_cycles <= 0; c_retired <= 0; c_freeze <= 0; c_stall <= 0; c_flush <= 0;
                c_sleep <= 0; c_irqs <= 0; c_buserr <= 0;
            end else if (soc_on) begin
                c_cycles  <= c_cycles  + 32'd1;
                c_retired <= c_retired + {31'd0, d_retire};
                c_freeze  <= c_freeze  + {31'd0, d_freeze};
                c_stall   <= c_stall   + {31'd0, d_stall};
                c_flush   <= c_flush   + {31'd0, d_flush};
                c_sleep   <= c_sleep   + {31'd0, d_sleep};
                c_irqs    <= c_irqs    + {31'd0, irq_out & ~irq_q};
                c_buserr  <= c_buserr  + {31'd0, bus_err};
            end
            // ---- PWM duty meter: 65536-clock window ----
            pwm_win <= pwm_win + 16'd1;
            if (pwm_win == 16'hFFFF) begin pwm_high <= pwm_acc + {16'd0, pwm_out}; pwm_acc <= 17'd0; end
            else                            pwm_acc  <= pwm_acc + {16'd0, pwm_out};
            // ---- LED helpers ----
            hb <= hb + 26'd1;
            irq_stretch <= irq_out ? 23'h7FFFFF : (irq_stretch != 0 ? irq_stretch - 23'd1 : 23'd0);
        end
    end

    // =========================================================================
    // Board outputs (RGB LEDs dimmed to 1/8: they are very bright)
    // =========================================================================
    wire dim = (hb[2:0] == 3'd0);
    assign led        = gpio_out[7:4];
    assign led4_b     = pwm_out & dim;
    assign led4_r     = 1'b0;
    assign led4_g     = 1'b0;
    assign led5_r     = bus_err & dim;
    assign led5_g     = soc_on & ~halted & hb[25] & dim;
    assign led5_b     = (irq_stretch != 0) & dim;
    assign ja_uart_tx = soc_uart_tx;
    assign ja_pwm     = pwm_out;
    assign ja_sample  = adc_sample;
endmodule

`default_nettype wire
