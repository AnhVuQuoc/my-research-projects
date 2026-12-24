# =============================================================================
# File    : fpga/build_pynq.tcl
# Project : Phase 5, RISC8 AXI4-Lite SoC (sky130 + PYNQ-Z2)
# Author  : Vu Quoc Anh (SE203519)
# Job     : Builds the PYNQ-Z2 overlay in batch mode:
#             1 project for xc7z020clg400-1 (PYNQ-Z2 board part if installed)
#             2 RTL: src/*.v (without the ASIC ROM and ASIC top), cpu_defs.vh,
#               fpga/p5_pynq_core.v, fpga/firmware.mem (program RAM start)
#             3 block design p5_bd: ZYNQ7 PS (M_AXI_GP0, FCLK_CLK0 = 100 MHz)
#               -> AXI interconnect -> p5_core (module reference) at 0x40000000,
#               board pins made external with the names used in pynq_z2.xdc
#             4 synthesis, implementation, bitstream, reports; at 100 MHz,
#               and again at 50 MHz (CLKS_PER_BIT 434) if setup WNS < 0
#             5 copies p5_soc.bit and p5_soc.hwh into fpga/overlay/ (the two
#               files PYNQ needs, with the same base name)
# Use     : from the project folder (Windows: Vivado Tcl shell or Ubuntu):
#             vivado -mode batch -source fpga/build_pynq.tcl
#           Vivado 2018.3 or newer (the PS IP version is found automatically,
#           version differences of the AXI automation are handled below). Board files are optional: PYNQ only loads
#           the PL bitstream and reads the clock settings from the .hwh.
# Notes   : every path is wrapped in [list ...] so a folder name with spaces
#           still works (lesson from Phase 4).
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set src  [file join $root src]
set fpga [file join $root fpga]
set proj [file join $root vivado_pynq]
set jobs 4

# ---------------- 1. project ----------------
create_project p5_pynq $proj -part xc7z020clg400-1 -force
if {[catch {set_property board_part tul.com.tw:pynq-z2:part0:1.0 [current_project]} err]} {
    puts "NOTE: PYNQ-Z2 board files not installed, using the part only ($err)"
}

# ---------------- 2. RTL ----------------
set rtl {}
foreach f [glob [file join $src *.v]] {
    set n [file tail $f]
    if {$n ne "prog_rom.v" && $n ne "risc8_soc_top.v"} { lappend rtl $f }
}
add_files -norecurse $rtl
add_files -norecurse [list [file join $src cpu_defs.vh]]
set_property file_type {Verilog Header} [get_files cpu_defs.vh]
add_files -norecurse [list [file join $fpga p5_pynq_core.v]]
add_files -norecurse [list [file join $fpga firmware.mem]]
set_property file_type {Memory Initialization Files} [get_files firmware.mem]
set_property include_dirs [list $src] [get_filesets sources_1]
add_files -fileset constrs_1 -norecurse [list [file join $fpga pynq_z2.xdc]]
update_compile_order -fileset sources_1

# ---------------- 3. block design ----------------
create_bd_design p5_bd
set ps_vlnv [lindex [get_ipdefs -all xilinx.com:ip:processing_system7:*] end]
set ps [create_bd_cell -type ip -vlnv $ps_vlnv ps7]
if {[get_property board_part [current_project]] ne ""} {
    apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
        -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} $ps
} else {
    apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
        -config {make_external "FIXED_IO, DDR" Master "Disable" Slave "Disable"} $ps
}
set_property -dict [list \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} \
    CONFIG.PCW_EN_RST0_PORT {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100}] $ps

set core [create_bd_cell -type module -reference p5_pynq_core p5_core]
# The -config keys of the AXI automation changed between Vivado versions:
# try the 2019+ form, then the 2018 form, then the oldest one.
set axi_cfgs [list \
    {Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/ps7/M_AXI_GP0} Slave {/p5_core/s_axi} ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}} \
    {Clk_master {Auto} Clk_slave {Auto} Clk_xbar {Auto} Master {/ps7/M_AXI_GP0} Slave {/p5_core/s_axi} intc_ip {New AXI Interconnect} master_apm {0}} \
    {Master "/ps7/M_AXI_GP0" Clk "Auto"}]
set axi_ok 0
foreach cfg $axi_cfgs {
    if {![catch {apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config $cfg [get_bd_intf_pins p5_core/s_axi]} err]} {
        set axi_ok 1; break
    }
    puts "NOTE: AXI automation form not accepted, trying the next one ($err)"
}
if {!$axi_ok} { error "AXI automation failed: connect ps7/M_AXI_GP0 to p5_core/s_axi by hand" }

# address: 64 KB at 0x4000_0000 (the core decodes 4 KB)
set seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces ps7/Data]]
foreach s $seg {
    if {[string match "*p5_core*" $s]} {
        if {[catch {set_property range 64K $s; set_property offset 0x40000000 $s} err]} {
            puts "NOTE: kept the automatic address ($err); Python reads it from the .hwh"
        }
    }
}

# board pins: same names as in pynq_z2.xdc
foreach {name dir width} {sw I 2 btn I 4 led O 4} {
    create_bd_port -dir $dir -from [expr {$width - 1}] -to 0 $name
    connect_bd_net [get_bd_ports $name] [get_bd_pins p5_core/$name]
}
foreach {name dir} {led4_r O led4_g O led4_b O led5_r O led5_g O led5_b O \
                    ja_uart_tx O ja_uart_rx I ja_pwm O ja_sample O} {
    create_bd_port -dir $dir $name
    connect_bd_net [get_bd_ports $name] [get_bd_pins p5_core/$name]
}

validate_bd_design
save_bd_design
set bd_file [get_files p5_bd.bd]
generate_target all $bd_file
set wrapper [make_wrapper -files $bd_file -top]
if {$wrapper eq "" || ![file exists $wrapper]} {
    set wrapper [lindex [glob -nocomplain [file join $proj p5_pynq.gen sources_1 bd p5_bd hdl p5_bd_wrapper.v] \
                                          [file join $proj p5_pynq.srcs sources_1 bd p5_bd hdl p5_bd_wrapper.v]] 0]
}
add_files -norecurse [list $wrapper]          ;# list: keeps a path with spaces as one file (fix from the _AG copy)
set_property top p5_bd_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1

# ---------------- 4. build (100 MHz first, 50 MHz if timing fails) ----------------
# The SoC critical path (bus response -> freeze -> whole pipeline -> PC / ROM)
# is about 6 ns in sky130 tt; on a -1 Zynq it may or may not fit in 10 ns.
# So the script measures instead of guessing: if setup WNS < 0 at 100 MHz it
# rebuilds at 50 MHz with CLKS_PER_BIT = 434, which keeps 115200 baud on PMOD.
# Optional on-board logic analyzer (rev 2): P5_ILA=1 vivado -mode batch -source ...
# adds `define P5_ILA (mark_debug on the CPU data port and the AXI handshakes
# in risc8_soc) and an ILA (2048 samples) on FCLK_CLK0; probes in p5_soc.ltx.
set use_ila [expr {[info exists ::env(P5_ILA)] && $::env(P5_ILA) eq "1"}]
# Rev 2: NO_CLOCK_GATE always (clock_gate.v passes the clock straight: no LUT
# in a clock path on the FPGA)
if {$use_ila} { set_property verilog_define {P5_ILA NO_CLOCK_GATE} [get_filesets sources_1] } \
else          { set_property verilog_define {NO_CLOCK_GATE} [get_filesets sources_1] }
proc add_ila {} {
    open_run synth_1 -name synth_1
    set nets [get_nets -hier -filter {MARK_DEBUG == 1}]
    if {[llength $nets] == 0} { puts "NOTE: no mark_debug nets, no ILA"; return }
    create_debug_core u_ila_0 ila
    set_property C_DATA_DEPTH 2048 [get_debug_cores u_ila_0]
    set_property C_INPUT_PIPE_STAGES 1 [get_debug_cores u_ila_0]
    set_property port_width 1 [get_debug_ports u_ila_0/clk]
    connect_debug_port u_ila_0/clk [get_nets -hier -filter {NAME =~ *FCLK_CLK0*}]
    set_property port_width [llength $nets] [get_debug_ports u_ila_0/probe0]
    connect_debug_port u_ila_0/probe0 $nets
    save_constraints -force
    close_design
}
proc build_once {jobs} {
    global use_ila proj
    reset_run synth_1
    launch_runs synth_1 -jobs $jobs
    wait_on_run synth_1
    if {$use_ila} { add_ila }
    launch_runs impl_1 -to_step write_bitstream -jobs $jobs
    wait_on_run impl_1
    open_run impl_1
    return [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
}
set fclk 100
set wns [build_once $jobs]
puts "Setup WNS at $fclk MHz: $wns ns"
if {$wns < 0} {
    close_design
    open_bd_design [get_files p5_bd.bd]
    set fclk 50
    set_property CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {50} [get_bd_cells ps7]
    set_property CONFIG.CLKS_PER_BIT {434} [get_bd_cells p5_core]
    validate_bd_design
    save_bd_design
    generate_target all [get_files p5_bd.bd]
    set wns [build_once $jobs]
    puts "Setup WNS at $fclk MHz: $wns ns"
}
report_timing_summary -file [file join $proj timing_summary.rpt]
report_utilization    -file [file join $proj utilization.rpt]
report_methodology    -file [file join $proj methodology.rpt]   ;# added after the _AG copy
set fh [open [file join $proj clock_used.txt] w]
puts $fh "FCLK_CLK0 = $fclk MHz, setup WNS = $wns ns"
close $fh

# ---------------- 5. overlay files for PYNQ ----------------
set ovl [file join $fpga overlay]
file mkdir $ovl
set bit [lindex [glob [file join $proj p5_pynq.runs impl_1 *.bit]] 0]
set hwh [lindex [glob -nocomplain [file join $proj p5_pynq.gen sources_1 bd p5_bd hw_handoff p5_bd.hwh] \
                                  [file join $proj p5_pynq.srcs sources_1 bd p5_bd hw_handoff p5_bd.hwh]] 0]
file copy -force $bit [file join $ovl p5_soc.bit]
file copy -force $hwh [file join $ovl p5_soc.hwh]
if {$use_ila} {
    set ltx [glob -nocomplain [file join $proj p5_pynq.runs impl_1 *.ltx]]
    if {[llength $ltx]} { file copy -force [lindex $ltx 0] [file join $ovl p5_soc.ltx] }
}
puts "Overlay ready: [file join $ovl p5_soc.bit] + p5_soc.hwh"
puts "Clock: FCLK_CLK0 = $fclk MHz, setup WNS = $wns ns (vivado_pynq/clock_used.txt)"
