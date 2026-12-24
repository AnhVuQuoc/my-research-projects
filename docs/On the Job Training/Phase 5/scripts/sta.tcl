# =============================================================================
# sta.tcl: Static Timing Analysis with OpenSTA, pre-layout (Phase 5)
# Author : Vu Quoc Anh (SE203519), course Part M
# -----------------------------------------------------------------------------
# Reads the synthesized netlist + Sky130 timing library + SDC, then reports
# setup (max) and hold (min) timing. Run with scripts/run_sta.sh.
# Wires are not placed yet, so this is an estimate; post-route STA is done
# by LibreLane (Part O).
# =============================================================================

read_liberty $::env(LIB)
read_verilog results/risc8_soc_top.synth.v
link_design risc8_soc_top
read_sdc constraints/risc8_soc.sdc

# Pre-layout only (the course Part M idea, adapted): the rst_n pin is already a
# false path (SDC 3b), but our synchronized reset rst_n_sync (reset_sync
# output, also a synchronous reset in the CPU) drives about 540 pins through
# one wire with no buffer yet, so its delay here is meaningless. LibreLane
# buffers it (repair_design, see scripts/sta_repair.tcl) and its signoff STA
# times it for real (setup and recovery / removal). So skip it here.
set rst_drv [get_pins -of_objects [get_nets rst_n_sync] -filter "direction==output"]
set_false_path -from [get_cells [lindex [split [get_full_name $rst_drv] /] 0]]

puts "\n==================== SETUP: 5 worst paths ===================="
report_checks -sort_by_slack -path_delay max -fields {slew cap input net fanout} \
    -format full_clock_expanded -group_path_count 5

puts "\n==================== HOLD: worst path =============================="
report_checks -sort_by_slack -path_delay min -fields {slew cap input net fanout} \
    -format full_clock_expanded -group_path_count 1

puts "\n==================== DESIGN RULES (slew / cap / fanout) ============"
report_check_types -max_slew -max_capacitance -max_fanout -violators

puts "\n==================== SUMMARY ======================================="
set wns_setup [worst_slack -max]
set wns_hold  [worst_slack -min]
set tns_setup [total_negative_slack -max]
set tns_hold  [total_negative_slack -min]
puts [format "Setup  WNS = %8.3f ns   TNS = %8.3f ns" $wns_setup $tns_setup]
puts [format "Hold   WNS = %8.3f ns   TNS = %8.3f ns" $wns_hold  $tns_hold]
if { $wns_setup >= 0 && $wns_hold >= 0 } {
    puts "TIMING MET at 100 MHz (WNS >= 0, TNS = 0)"
} else {
    puts "TIMING VIOLATED - fix the worst paths listed above"
}
