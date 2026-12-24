# =============================================================================
# slew_margin.tcl: slew and capacitance violations of a routed run for one
# liberty (Rev 3.1). Author: Vu Quoc Anh (SE203519)
# run_slew_margin.sh calls it with liberty copies whose max_transition and
# max_capacitance limits are scaled to 100, 90, 80 and 70 %, which shows how
# close a run is to the limits even when it has 0 violations.
# env: LIB NETLIST SPEF SDC (+ TLEF CLEF ELEF in OpenROAD)
# =============================================================================
source scripts/read_design.tcl                ;# run from the project folder
puts "RESULT [sta::max_slew_violation_count] [sta::max_capacitance_violation_count]"
