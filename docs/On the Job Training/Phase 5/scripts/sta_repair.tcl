# =============================================================================
# sta_repair.tcl: why STA before layout is negative, and what the flow fixes
# Author : Vu Quoc Anh (SE203519), Phase 4 script reused for Phase 5
# Run    : bash scripts/run_sta_repair.sh   (LibreLane tool shell, needs openroad)
# A  the synthesized netlist as it is (same as scripts/sta.tcl)
# B  A with the reset synchronizer flip-flop cut out of timing
#    (shows how much of A comes from the rst_n_sync net alone)
# C  A after 'repair_design': the buffering and resizing step that LibreLane
#    runs after global placement (fanout <= 10 from the SDC). No placement and
#    no wires here, so C is optimistic: the real flow adds wire delay.
# =============================================================================
read_lef $::env(TLEF)
read_lef $::env(CLEF)
read_liberty $::env(LIB)
read_verilog results/risc8_soc_top.synth.v
link_design risc8_soc_top
read_sdc constraints/risc8_soc.sdc

set net  [get_nets rst_n_sync]
set drv  [get_pins -of_objects $net -filter "direction==output"]
set nfo  [llength [get_pins -of_objects $net -filter "direction==input"]]
set cell [get_cells [lindex [split [get_full_name $drv] /] 0]]
set wsA  [sta::worst_slack -max]
report_checks -path_delay max -fields {fanout slew} -format full

set_disable_timing $cell
set wsB  [sta::worst_slack -max]
unset_disable_timing $cell

set_dont_use {*lpflow* *probe*}
repair_design -max_wire_length 0
set wsC  [sta::worst_slack -max]
set whC  [sta::worst_slack -min]

puts "\n==================== WHY STA BEFORE LAYOUT IS NEGATIVE ===================="
puts [format "rst_n_sync is driven by %s with fanout %d" [get_full_name $drv] $nfo]
puts [format "A  synthesized netlist                         setup WNS %7.3f ns" $wsA]
puts [format "B  reset synchronizer cut out of timing         setup WNS %7.3f ns" $wsB]
puts [format "C  after repair_design (buffers, no wires yet)  setup WNS %7.3f ns  hold WNS %7.3f ns" $wsC $whC]
puts "Judge timing on the routed result (make summary, make corners)."
