# =============================================================================
# clock_latency.tcl: clock arrival at every flip-flop and ICG cell (Rev 3.1)
# Author : Vu Quoc Anh (SE203519)
# Reads the routed netlist with its SPEF, propagates the clock, writes one line
# per clock pin to OUT (<pin> <cell> <arrival ns> <clock net>) and the table
# per clock branch to REPORT. Rev 3.1: the table is made here in Tcl, so the
# LibreLane tool shell needs no Python. env: LIB NETLIST SPEF SDC OUT REPORT TAG CORNER
# =============================================================================
source scripts/read_design.tcl                ;# run from the project folder

set groups {"CPU, gated clock" "bus, always on ICG" "root clock (no ICG)" "ICG cells (CLK pin)"}
foreach g $groups { set n($g) 0 }
set fh [open $::env(OUT) w]
set ff_lo ""; set ff_hi ""
foreach p [get_pins -hierarchical */CLK] {
    set ref [get_property [get_cells -of_objects $p] ref_name]
    if {![string match "*__df*" $ref] && ![string match "*__dlclkp*" $ref]} { continue }
    set a [get_property $p arrival_max_rise]
    if {$a eq "" || ![string is double -strict $a]} { continue }
    set net [get_full_name [get_nets -of_objects $p]]
    set pin [get_full_name $p]
    puts $fh "$pin $ref $a $net"
    set arr($pin) $a
    if {![string match "*dlclkp*" $ref]} { set isff($pin) 1 }
    if {[string match "*dlclkp*" $ref]} {
        set g "ICG cells (CLK pin)"
    } elseif {[string match "*cpu_clk*" $net]} {
        set g "CPU, gated clock"
    } elseif {[string match "*clk_aon*" $net]} {
        set g "bus, always on ICG"
    } else {
        set g "root clock (no ICG)"
    }
    if {$n($g) == 0} { set lo($g) $a; set hi($g) $a } else {
        if {$a < $lo($g)} { set lo($g) $a }
        if {$a > $hi($g)} { set hi($g) $a }
    }
    incr n($g)
    if {$g ne "ICG cells (CLK pin)"} {
        if {$ff_lo eq "" || $a < [lindex $ff_lo 0]} { set ff_lo [list $a $pin] }
        if {$ff_hi eq "" || $a > [lindex $ff_hi 0]} { set ff_hi [list $a $pin] }
    }
}
close $fh
set rh [open $::env(REPORT) w]
set rc ""
if {[info exists ::env(RC)]} { set rc ", RC $::env(RC)" }
puts $rh "Clock arrival per branch, $::env(TAG), $::env(CORNER) corner$rc (ns, SPEF, propagated clock)"
puts $rh [format "%-26s%7s%9s%9s%9s" branch sinks min max spread]
foreach g $groups {
    if {$n($g) == 0} { continue }
    puts $rh [format "%-26s%7d%9.3f%9.3f%9.3f" $g $n($g) $lo($g) $hi($g) [expr {$hi($g) - $lo($g)}]]
}
if {$ff_lo ne ""} {
    puts $rh ""
    puts $rh [format "Flip-flop to flip-flop skew (max - min arrival): %.3f ns" [expr {[lindex $ff_hi 0] - [lindex $ff_lo 0]}]]
    puts $rh [format "  earliest %s %.3f, latest %s %.3f" [lindex $ff_lo 1] [lindex $ff_lo 0] [lindex $ff_hi 1] [lindex $ff_hi 0]]
    puts $rh "(an upper bound: the real skew of a timing path is between its two flip-flops only)"
}
# Patch 15: local skew, i.e. only between flip-flops that a data path joins.
# For the worst setup path and the worst hold path of every endpoint, skew =
# capture clock arrival minus launch clock arrival (information, not graded).
proc p5_paths {groups args} {
    if {![catch {set r [find_timing_paths {*}$args -group_path_count $groups -endpoint_path_count 1]}]} { return $r }
    if {![catch {set r [find_timing_paths {*}$args -group_count $groups -endpoint_count 1]}]} { return $r }
    return [find_timing_paths {*}$args]
}
set nloc 0; set lo_s ""; set hi_s ""; set big ""
foreach dly {max min} {
    foreach pe [p5_paths 100000 -path_delay $dly] {
        # pin names only (a name without "/" is a top level port, which has no
        # flip-flop, and endpoint_clock_pin crashes some OpenSTA builds on ports)
        set epn [get_full_name [get_property $pe endpoint]]
        set spn [get_full_name [get_property $pe startpoint]]
        set ce [string last "/" $epn]
        set cs [string last "/" $spn]
        if {$ce < 0 || $cs < 0} { continue }
        set cpin "[string range $epn 0 [expr {$ce - 1}]]/CLK"
        set lpin "[string range $spn 0 [expr {$cs - 1}]]/CLK"
        if {![info exists isff($cpin)] || ![info exists isff($lpin)]} { continue }
        set sk [expr {$arr($cpin) - $arr($lpin)}]
        incr nloc
        if {$lo_s eq "" || $sk < $lo_s} { set lo_s $sk }
        if {$hi_s eq "" || $sk > $hi_s} { set hi_s $sk }
        if {$big eq "" || abs($sk) > abs([lindex $big 0])} { set big [list $sk $lpin $cpin] }
    }
}
if {$nloc > 0} {
    puts $rh [format "Local skew (capture minus launch, worst setup and hold path of each endpoint, %d pairs): largest |skew| %.3f ns" $nloc [expr {abs([lindex $big 0])}]]
    puts $rh [format "  %s -> %s, range %.3f to %.3f ns" [lindex $big 1] [lindex $big 2] $lo_s $hi_s]
}
# Rev 3.1: the clock gating check of every ICG cell. The flow's "clock skew"
# metric (skew.max.rpt) is the pair flip-flop -> ICG CLK pin of this check,
# which is large on purpose (the ICG sits near the clock root). What matters
# is that the check itself has positive setup and hold slack.
foreach gp [get_pins -hierarchical */GATE] {
    set ref [get_property [get_cells -of_objects $gp] ref_name]
    if {![string match "*dlclkp*" $ref]} { continue }
    set s_setup ""; set s_hold ""
    foreach {dly var} {max s_setup min s_hold} {
        # -group_path_count is -group_count in older OpenSTA/OpenROAD builds
        if {[catch {set pes [find_timing_paths -to $gp -path_delay $dly -group_path_count 1]}]} {
            if {[catch {set pes [find_timing_paths -to $gp -path_delay $dly -group_count 1]}]} {
                set pes [find_timing_paths -to $gp -path_delay $dly]
            }
        }
        set pe [lindex $pes 0]
        if {$pe ne ""} { set $var [get_property $pe slack] }
    }
    if {$s_setup ne "" && $s_hold ne ""} {
        puts $rh [format "ICG gating check %s: setup slack %.3f ns, hold slack %.3f ns" [get_full_name $gp] $s_setup $s_hold]
    }
}
close $rh
puts "RESULT wrote $::env(REPORT)"
