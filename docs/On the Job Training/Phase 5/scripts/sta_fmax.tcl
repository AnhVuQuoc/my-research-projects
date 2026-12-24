# =============================================================================
# sta_fmax.tcl: pre-layout STA for one corner (Phase 5, Vu Quoc Anh, SE203519)
# -----------------------------------------------------------------------------
# Reads one liberty corner, the netlist and the course SDC, then reports setup
# WNS / TNS and hold WNS at the SDC period. Fmax is the frequency at which
# setup WNS would be exactly 0 (uncertainty and I/O delays stay fixed):
#     T_min = T_sdc - WNS_setup        Fmax = 1000 / T_min  MHz
# Called once per corner by scripts/run_sta_fmax.sh.
# env: LIB (liberty file), CORNER (tt / ss / ff), NETLIST, SDC
# =============================================================================
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design risc8_soc_top
read_sdc $::env(SDC)

# Pre-layout only (the course Part M idea, adapted): the rst_n pin is already a
# false path (SDC 3b), but our synchronized reset rst_n_sync (reset_sync
# output, also a synchronous reset in the CPU) drives about 540 pins through
# one wire with no buffer yet, so its delay here is meaningless. LibreLane
# buffers it (repair_design, see scripts/sta_repair.tcl) and its signoff STA
# times it for real (setup and recovery / removal). So skip it here.
set rst_drv [get_pins -of_objects [get_nets rst_n_sync] -filter "direction==output"]
set_false_path -from [get_cells [lindex [split [get_full_name $rst_drv] /] 0]]

set c  $::env(CORNER)
set T  [get_property [get_clocks clk] period]
set ws [worst_slack -max]
set ts [total_negative_slack -max]
set wh [worst_slack -min]
set th [total_negative_slack -min]
set tmin [expr {$T - $ws}]
puts [format "RESULT %-3s T=%.3f setupWNS=%.3f setupTNS=%.3f holdWNS=%.3f holdTNS=%.3f Tmin=%.3f Fmax=%.1f" \
    $c $T $ws $ts $wh $th $tmin [expr {1000.0 / $tmin}]]

puts "\n---- $c: 10 worst setup endpoints ----"
report_checks -path_delay max -group_path_count 10 -endpoint_path_count 1 -format end
puts "\n---- $c: worst setup path ----"
report_checks -path_delay max -fields {fanout slew} -format full
puts "\n---- $c: worst hold path ----"
report_checks -path_delay min -format full
