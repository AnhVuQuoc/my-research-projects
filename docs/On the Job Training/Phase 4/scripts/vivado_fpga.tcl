# =============================================================================
# vivado_fpga.tcl: build the Basys 3 bitstream of the Phase 4 chip
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# Creates vivado_fpga/p4_basys3.xpr with src/*.v + src/cpu_defs.vh +
# fpga/risc8_uart_basys3.v (top) + fpga/basys3.xdc, then runs synthesis,
# implementation and write_bitstream. The ASIC SDC is deliberately not added.
# Use (Vivado Tcl console):
#   cd {C:/path/to/p4_risc8_uart_asic_SE203519}
#   source scripts/vivado_fpga.tcl
# Result: vivado_fpga/p4_basys3.runs/impl_1/risc8_uart_basys3.bit
# Then: Open Hardware Manager > Open Target > Auto Connect > Program Device.
# Paths: every single path is wrapped in [list ...]. Vivado reads file
# arguments as Tcl lists, so a path with spaces ("Quoc Anh Vu") would
# otherwise be split into several file names.
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set src  [file join $root src]

create_project p4_basys3 [file join $root vivado_fpga] -part xc7a35tcpg236-1 -force

add_files -norecurse [glob [file join $src *.v]]
add_files -norecurse [list [file join $src cpu_defs.vh]]
set_property file_type {Verilog Header} [get_files cpu_defs.vh]
add_files -norecurse [list [file join $root fpga risc8_uart_basys3.v]]
set_property include_dirs [list $src] [get_filesets sources_1]
set_property top risc8_uart_basys3 [get_filesets sources_1]
add_files -fileset constrs_1 -norecurse [list [file join $root fpga basys3.xdc]]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 4
wait_on_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

open_run impl_1
report_timing_summary -file [file join $root vivado_fpga timing_summary.rpt]
report_utilization    -file [file join $root vivado_fpga utilization.rpt]
puts "Bitstream: [file join $root vivado_fpga p4_basys3.runs impl_1 risc8_uart_basys3.bit]"
