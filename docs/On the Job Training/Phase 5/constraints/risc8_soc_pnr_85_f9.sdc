# =============================================================================
# risc8_soc_pnr_85_f9.sdc: implementation constraints, Rev 3.1 patch 18
# Author : Vu Quoc Anh (SE203519)
# Same as risc8_soc_pnr_85.sdc (clock 8.5 ns during implementation) except
# set_max_fanout 9 instead of 10. Antenna repair runs after the resizer and
# adds a diode to some long nets, and STA counts the diode as one more load:
# run_r33 had 5 data nets with 10 logic loads + 1 diode = fanout 11. With the
# resizer working to 9, a net with one diode stays at 10. Signoff STA still
# uses risc8_soc.sdc (set_max_fanout 10, the course rule, P5 Lab Manual Part L).
# =============================================================================
# =============================================================================
# risc8_soc.sdc: timing constraints for risc8_soc_top (Phase 5)
# Author : Vu Quoc Anh (SE203519), from the course SDC (P5 Lab Manual, Part L)
# Rev 2  : separate setup / hold uncertainty (section 2)
# -----------------------------------------------------------------------------
# Used by: LibreLane / OpenLane (PNR_SDC_FILE, SIGNOFF_SDC_FILE), scripts/sta*.tcl
# Units  : ns, pF (from the Sky130 liberty files)
# Differences from the course SDC (pins and section 3b):
#   * our pins: gpio_in[7:0] (NEW, buttons/switches), adc_ch[1:0], irq_out;
#     no cap_in / timer_irq (the Phase 3 timer has no capture pin)
#   * 3b: rst_n, uart_rx, gpio_in[*] and adc_cmp are asynchronous to clk by
#     nature (button, serial line from another clock, switches, analog
#     comparator). Each enters through a 2 flip-flop synchronizer
#     (reset_sync, uart_rx, apb_gpio, sar_adc_ctrl CMP_SYNC = 1), the circuit
#     that handles their timing, so STA must not time pin -> first flip-flop.
#     Recovery / removal are still checked on every flip-flop that the
#     synchronized reset drives. Same idea as Phase 4.
# =============================================================================

# 1. Clock: 100 MHz -> period 10 ns, 50% duty cycle
create_clock -name clk -period 8.5 [get_ports clk]

# 2. Clock quality: margin and edge rate
#    Setup and hold get different margins (P5 step 1). Setup uncertainty
#    covers jitter (cycle to cycle) + estimated skew before CTS. Jitter does
#    NOT move the launch and capture edges of a hold check apart (it is the
#    same edge), so hold only needs a small margin for what STA does not model.
#    With one 0.25 ns value for both, the resizer (which adds its own 0.1 ns
#    hold margin) saw 608 hold "violations" at the ff corner and inserted 628
#    delay cells (11.6 % of the cell area). Measured on the post-CTS netlist:
#    hold uncertainty 0.25 -> 803 endpoints under the margin, 0.08 -> 5.
set_clock_uncertainty -setup 0.25 [get_clocks clk]
set_clock_uncertainty -hold  0.08 [get_clocks clk]
set_clock_transition  0.15 [get_clocks clk]

# 3. Input delays: signals arrive 2 ns (20% of the period) after the clock edge
set_input_delay 2.0 -clock clk [get_ports {rst_n uart_rx gpio_in[*] adc_cmp}]

# 3b. Asynchronous inputs, timed by their synchronizers instead (P4 F1 / F6, P5)
set_false_path -from [get_ports {rst_n uart_rx gpio_in[*] adc_cmp}]

# 4. Output delays: the outside world needs the outputs 2 ns before the next edge
set_output_delay 2.0 -clock clk [get_ports {uart_tx gpio_out[*] pwm_out irq_out}]
set_output_delay 2.0 -clock clk [get_ports {adc_dac[*] adc_ch[*] adc_sample bus_err halted}]

# 5. What drives the inputs and what loads the outputs
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin Y [get_ports {rst_n uart_rx gpio_in[*] adc_cmp}]
set_load 0.0334 [all_outputs]

# 6. Design rules
# patch 18: 9 during implementation, 10 at signoff (risc8_soc.sdc)
set_max_fanout 9 [current_design]
