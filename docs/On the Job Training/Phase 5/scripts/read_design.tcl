# =============================================================================
# read_design.tcl: read liberty, netlist, SDC and SPEF for the Rev 3 STA
# scripts, in OpenSTA ('sta') or in OpenROAD (Rev 3.1). Author: Vu Quoc Anh (SE203519)
# OpenROAD needs the LEF files before link_design ("ORD-2010 no technology
# has been read"), OpenSTA has no read_lef. env: LIB NETLIST SDC SPEF, and
# TLEF CLEF ELEF for OpenROAD
# =============================================================================
if {[info commands read_lef] ne "" && [info exists ::env(TLEF)]} {
    read_lef $::env(TLEF)
    read_lef $::env(CLEF)
    if {[info exists ::env(ELEF)] && [file exists $::env(ELEF)]} { read_lef $::env(ELEF) }
}
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design risc8_soc_top
read_sdc $::env(SDC)
set_propagated_clock [all_clocks]
read_spef $::env(SPEF)
# build the timing graph before pin properties are read (old OpenROAD
# crashes in get_property arrival_max_rise without it)
report_worst_slack -max -digits 3
