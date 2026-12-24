# =============================================================================
# risc8_uart.sdc: timing constraints for risc8_uart_top (Phase 4)
# Author : Vu Quoc Anh (SE203519), from the course D42 SDC
# -----------------------------------------------------------------------------
# Used by: OpenLane (PNR_SDC_FILE, SIGNOFF_SDC_FILE) and scripts/sta*.tcl
# Units  : ns, pF (from the Sky130 liberty files)
# P4 changes (sections 3b and 7 are new, everything else is the course SDC):
#   rst_n and uart_rx are asynchronous to clk by nature (a reset button and a
#   serial line from another clock domain). Both now enter through a 2-FF
#   synchronizer (reset_sync, uart_rx), which is the circuit that handles
#   their timing, so STA must not time the pin to the first flip-flop:
#   set_false_path from both ports. Recovery / removal are still checked on
#   every flip-flop that the synchronized reset (u_rst ff2) drives.
#   The input delay stays on the ports, so the slew and load the driving cell
#   creates are still computed (and repaired) as before.
# =============================================================================

# 1. Clock: period 5 ns (200 MHz), 50% duty cycle. The achieved Fmax of each
#    corner is reported separately (scripts/run_sta_fmax.sh, runs/*/metrics).
create_clock -name clk -period 5.0 [get_ports clk]

# 2. Clock quality: jitter / skew margin and edge rate
set_clock_uncertainty 0.25 [get_clocks clk]
set_clock_transition  0.15 [get_clocks clk]

# 3. Input delays: signals arrive 1 ns (20% of the period) after the clock edge
set_input_delay 1.0 -clock clk [get_ports {rst_n uart_rx}]

# 3b. Asynchronous inputs, timed by their synchronizers instead (P4, F1 / F6)
set_false_path -from [get_ports {rst_n uart_rx}]

# 4. Output delays: the outside world needs the outputs 1 ns before the next edge
set_output_delay 1.0 -clock clk [get_ports {uart_tx halted}]

# 5. What drives the inputs and what loads the outputs
set_driving_cell -lib_cell sky130_fd_sc_hd__inv_2 -pin Y [get_ports {rst_n uart_rx}]
set_load 0.0334 [all_outputs]

# 6. Design rules
set_max_fanout 10 [current_design]
