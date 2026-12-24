# =============================================================================
# sta_derate.tcl: setup and hold slack of one corner, without and with a
# flat timing derate (on chip variation margin), Rev 3.1 patch 15
# Author : Vu Quoc Anh (SE203519)
# Reads the routed netlist, the signoff SDC and the SPEF of one RC corner with
# the liberty of one process corner (scripts/read_design.tcl), then reports
# the worst slack and the total negative slack for setup and hold, first as
# the flow computes them (to check that this script matches metrics.json),
# then with set_timing_derate -early (1 minus D) -late (1 plus D) on cell and net
# delays of clock and data paths. D = DERATE_PCT / 100 (default 5, the value
# of TIME_DERATING_CONSTRAINT in LibreLane). The SDC clock uncertainty stays.
# Clock reconvergence pessimism removal is on by default in OpenSTA.
# env: LIB NETLIST SDC SPEF CORNER PART (output line) DERATE_PCT
# =============================================================================
source scripts/read_design.tcl                ;# run from the project folder

# find_timing_paths option names: -group_path_count / -endpoint_path_count in
# new OpenSTA, -group_count / -endpoint_count in older builds
proc p5_paths {groups args} {
    if {![catch {set r [find_timing_paths {*}$args -group_path_count $groups -endpoint_path_count 1]}]} { return $r }
    if {![catch {set r [find_timing_paths {*}$args -group_count $groups -endpoint_count 1]}]} { return $r }
    return [find_timing_paths {*}$args]
}

# worst slack (over all path groups) and total negative slack (all endpoints)
proc p5_ws_tns {dly} {
    set ws ""
    foreach pe [p5_paths 1 -path_delay $dly -sort_by_slack] {
        set s [get_property $pe slack]
        if {![string is double -strict $s]} { continue }
        if {$ws eq "" || $s < $ws} { set ws $s }
    }
    set tns 0.0
    foreach pe [p5_paths 100000 -path_delay $dly -slack_max 0] {
        set s [get_property $pe slack]
        if {[string is double -strict $s] && $s < 0} { set tns [expr {$tns + $s}] }
    }
    if {$ws eq ""} { set ws 0.0 }
    return [list $ws $tns]
}

set d [expr {(([info exists ::env(DERATE_PCT)]) ? $::env(DERATE_PCT) : 5.0) / 100.0}]
lassign [p5_ws_tns max] s0 st0
lassign [p5_ws_tns min] h0 ht0
set_timing_derate -early [expr {1.0 - $d}]
set_timing_derate -late  [expr {1.0 + $d}]
lassign [p5_ws_tns max] s1 st1
lassign [p5_ws_tns min] h1 ht1

set fh [open $::env(PART) w]
puts $fh [format "%-18s %8.3f %8.3f %9.3f %8.3f %8.3f %9.3f" $::env(CORNER) $s0 $s1 $st1 $h0 $h1 $ht1]
close $fh
puts "RESULT wrote $::env(PART)"
