# =============================================================================
# vivado_project.tcl: Vivado project for the Phase 4 RTL simulations
# Author : Vu Quoc Anh (SE203519)
# -----------------------------------------------------------------------------
# Creates vivado/p4_vivado.xpr next to this project, with
#   sources_1  : src/*.v + src/cpu_defs.vh (Verilog Header), include dir src/,
#                top risc8_uart_top
#   sim_1      : tb/tb_risc8_uart.v        (course testbench)
#   sim_uart   : tb/tb_uart8_cpu_if.v      (UART unit testbench)
#   sim_irq    : tb/tb_risc8_uart_irq.v    (interrupt testbench)
#   sim_basys3 : tb/tb_basys3.v + fpga/risc8_uart_basys3.v (board wrapper, 100 MHz)
#   sim_rst    : tb/tb_reset_sync.v        (reset synchronizer alone)
#   sim_cpu    : tb/tb_cpu_top.v           (cpu_top alone, bus-level UART model)
#   Phase 3 regression (own sources, SOURCE_SET empty, .mem files copied to xsim):
#   sim_p3_irq : phase3_regression tb_irq_unit
#   sim_p3_cpu : phase3_regression tb_cpu      (program.mem, prog_*.mem)
#   sim_p3_cirq: phase3_regression tb_cpu_irq  (program.mem, 400 random programs)
#   sim_p3_soc : phase3_regression tb_soc      (mem/soc_demo.mem from asm8.py)
#   sim_gls    : results/risc8_uart_top.gate_flat.v + course testbench with
#                GATE_LEVEL defined, WITHOUT the RTL sources (SOURCE_SET empty),
#                so the gate netlist replaces the RTL module of the same name
# The part only matters for FPGA synthesis, which this project does not need.
# Use (Vivado Tcl console, Vivado 2018.3 or newer):
#   cd {C:/path/to/p4_risc8_uart_asic_SE203519}
#   source scripts/vivado_project.tcl
#   p4_sim sim_1          ;# close old sims, compile, elaborate, run to $finish
#   p4_sim sim_uart
#   p4_sim sim_irq
#   p4_sim sim_basys3     ;# about 1 ms simulated, 100 MHz clock
#   p4_sim sim_gls        ;# gate level, 1736 clocks per UART bit (about 1 to 3 min)
#   p4_sim sim_rst
#   p4_sim sim_cpu
#   p4_sim_all            ;# every simset above, one PASS / FAILED line each
# Paths: every single path is wrapped in [list ...]. Vivado reads file
# arguments as Tcl lists, so a path with spaces ("Quoc Anh Vu") would
# otherwise be split into several file names.
# =============================================================================
set root [file normalize [file join [file dirname [info script]] ..]]
set src  [file join $root src]
set tb   [file join $root tb]

create_project p4_vivado [file join $root vivado] -part xc7a35tcpg236-1 -force

# ---- design sources ----------------------------------------------------------
add_files -norecurse [glob [file join $src *.v]]
add_files -norecurse [list [file join $src cpu_defs.vh]]
set_property file_type {Verilog Header} [get_files cpu_defs.vh]
set_property include_dirs [list $src] [get_filesets sources_1]
set_property top risc8_uart_top [get_filesets sources_1]
update_compile_order -fileset sources_1

# ---- helper: one simulation set per testbench ------------------------------
proc p4_simset {name tbfile top} {
    if {[llength [get_filesets -quiet $name]] == 0} { create_fileset -simset $name }
    add_files -fileset $name -norecurse [list $tbfile]
    set_property include_dirs [list $::src] [get_filesets $name]
    set_property top $top [get_filesets $name]
    set_property top_lib xil_defaultlib [get_filesets $name]
}
p4_simset sim_1    [file join $tb tb_risc8_uart.v]     tb_risc8_uart
p4_simset sim_uart [file join $tb tb_uart8_cpu_if.v]   tb_uart8_cpu_if
p4_simset sim_irq  [file join $tb tb_risc8_uart_irq.v] tb_risc8_uart_irq
p4_simset sim_basys3 [file join $tb tb_basys3.v]       tb_basys3
add_files -fileset sim_basys3 -norecurse [list [file join $root fpga risc8_uart_basys3.v]]

p4_simset sim_rst  [file join $tb tb_reset_sync.v]     tb_reset_sync
p4_simset sim_cpu  [file join $tb tb_cpu_top.v]        tb_cpu_top

# ---- Phase 3 regression: its own cpu_top (PROGRAM_FILE + $readmemh), so the
# P4 sources are left out (SOURCE_SET empty). Every .mem file added to a simset
# is copied by Vivado into the xsim run folder, where $readmemh("x.mem") looks.
set p3 [file join $root phase3_regression]
set p3cpu {alu control_unit predecode_register cpu_top data_memory ex_mem_register
           flag_register forwarding_unit halt_unit hazard_unit id_ex_register
           instruction_memory instruction_register irq_unit mem_wb_register mux2 mux3
           program_counter register_file}
set p3per {timer8 sar_adc_ctrl sync_fifo apb_regs8 timer_adc8_top timer_adc8_cpu_if}
proc p3_files {dir names} {
    set out {}
    foreach n $names { lappend out [file join $dir $n.v] }
    return $out
}
set p3_cpu_files [concat [p3_files [file join $p3 rtl cpu] $p3cpu] \
                         [list [file join $p3 tb cpu isa_reference_model.v]]]
set p3_mems [list [file join $p3 rtl cpu program.mem]]
foreach m {arith logic mem branch wrap} { lappend p3_mems [file join $p3 tb cpu prog_$m.mem] }
set soc_mem [file join $p3 mem soc_demo.mem]

proc p3_simset {name top files} {
    if {[llength [get_filesets -quiet $name]] == 0} { create_fileset -simset $name }
    set_property SOURCE_SET {} [get_filesets $name]
    add_files -fileset $name -norecurse $files
    set_property include_dirs [list [file join $::p3 rtl cpu]] [get_filesets $name]
    set_property top $top [get_filesets $name]
    set_property top_lib xil_defaultlib [get_filesets $name]
}
p3_simset sim_p3_irq  tb_irq_unit [list [file join $p3 rtl cpu irq_unit.v] [file join $p3 tb cpu tb_irq_unit.v]]
p3_simset sim_p3_cpu  tb_cpu      [concat $p3_cpu_files $p3_mems [list [file join $p3 tb cpu tb_cpu.v]]]
p3_simset sim_p3_cirq tb_cpu_irq  [concat $p3_cpu_files $p3_mems [list [file join $p3 tb cpu tb_cpu_irq.v]]]
if {[file exists $soc_mem]} {
    p3_simset sim_p3_soc tb_soc [concat $p3_cpu_files \
        [p3_files [file join $p3 rtl periph] $p3per] \
        [list [file join $p3 rtl soc_top.v] [file join $p3 tb model afe_model.v] \
              [file join $p3 tb soc tb_soc.v] $soc_mem]]
} else {
    puts "NOTE: $soc_mem missing, run in the project folder:"
    puts "      python scripts/asm8.py phase3_regression/asm/soc_demo.asm phase3_regression/mem/soc_demo.mem"
}

# ---- gate level simulation set (netlist made by 'make gls' or shipped in results/)
set gate [file join $root results risc8_uart_top.gate_flat.v]
if {[file exists $gate]} {
    create_fileset -simset sim_gls
    set_property SOURCE_SET {} [get_filesets sim_gls]
    add_files -fileset sim_gls -norecurse [list $gate [file join $tb tb_risc8_uart.v]]
    set_property verilog_define {GATE_LEVEL} [get_filesets sim_gls]
    set_property top tb_risc8_uart [get_filesets sim_gls]
    set_property top_lib xil_defaultlib [get_filesets sim_gls]
} else {
    puts "NOTE: $gate not found, sim_gls not created (run 'make gls' in WSL first)"
}

# ---- run one simulation set to the end (the testbenches call $finish) ----
# ---- close every open simulation (not only the current one) ----------------
proc p4_close_all_sims {} {
    if {[catch {get_sims -quiet} sims]} { set sims {} }
    foreach s $sims { catch {current_sim $s; close_sim -force -quiet} }
    catch {close_sim -force -quiet}
}

# ---- run one simulation set to the end (the testbenches call $finish) ----
# xsim.simulate.runtime = -all: the whole run happens inside launch_simulation,
# so every $display line is also written to xsim/simulate.log.
proc p4_sim {name} {
    p4_close_all_sims
    current_fileset -simset [get_filesets $name]
    set_property -name {xsim.simulate.runtime} -value {-all} -objects [get_filesets $name]
    launch_simulation -simset $name
}

# ---- run every simulation set and print one result line each --------------
# The log is read only AFTER close_sim, when xsim has flushed it to disk.
proc p4_sim_all {} {
    set res {}
    foreach name {sim_rst sim_uart sim_cpu sim_1 sim_irq sim_basys3
                  sim_p3_irq sim_p3_cpu sim_p3_cirq sim_p3_soc} {
        if {[llength [get_filesets -quiet $name]] == 0} { continue }
        set log [file join [get_property DIRECTORY [current_project]] \
                 p4_vivado.sim $name behav xsim simulate.log]
        catch {file delete -force $log}                  ;# no stale result from an older run
        if {[catch {p4_sim $name} err]} {
            lappend res [format "%-12s LAUNCH ERROR: %s" $name [lindex [split $err "\n"] 0]]
            p4_close_all_sims
            continue
        }
        p4_close_all_sims
        set line "no result line in simulate.log (scroll the Tcl console for $name)"
        if {[file exists $log]} {
            set fh [open $log r]
            foreach l [split [read $fh] "\n"] {
                if {[regexp {^(PASS|FAILED|TEST PASSED|TEST FAILED)} $l]} { set line $l }
            }
            close $fh
        }
        lappend res [format "%-12s %s" $name $line]
    }
    puts "==================== P4 simulation summary ===================="
    foreach r $res { puts $r }
}

current_fileset -simset [get_filesets sim_1]
puts "P4 project ready. Run: p4_sim <simset>  or  p4_sim_all"
puts "  P4 : sim_rst sim_uart sim_cpu sim_1 sim_irq sim_basys3 sim_gls"
puts "  P3 : sim_p3_irq sim_p3_cpu sim_p3_cirq sim_p3_soc"
