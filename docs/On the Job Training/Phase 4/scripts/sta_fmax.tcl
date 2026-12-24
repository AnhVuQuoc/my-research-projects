# =============================================================================
# sta_fmax.tcl: pre-layout STA for one corner (Phase 4, Vu Quoc Anh, SE203519)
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
link_design risc8_uart_top
read_sdc $::env(SDC)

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
