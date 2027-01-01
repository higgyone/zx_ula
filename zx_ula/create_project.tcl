# Creates zx_ula.xpr. Run ONCE, then commit zx_ula.xpr; after that just open it.
#
# Vivado Tcl console:   source <path to repo>/zx_ula/create_project.tcl
# or a shell:           vivado -mode batch -source zx_ula/create_project.tcl
#
# The ULA and T80 files are used in place from their submodules, not copied.

set root [file normalize [file dirname [info script]]]
set ula  $root/ula/ULA.srcs
set t80  $root/t80
set srcs $root/zx_ula.srcs

if {[file exists $root/zx_ula.xpr]} {
    error "zx_ula.xpr already exists: open it instead of re-creating it."
}
if {![file exists $ula/sources_1/new/ULA.vhd] || ![file exists $t80/T80pa.vhd]} {
    error "Submodules are empty. Run: git submodule update --init"
}

# create_project refuses to run while zx_ula.srcs exists, and -force could delete
# it. So move it aside, create the project, and put it back (also on an error).
set aside $root/zx_ula.srcs.aside
if {[file exists $aside]} {
    error "$aside is left over from a failed run: rename it back to zx_ula.srcs first."
}
file rename $srcs $aside
set failed [catch {create_project zx_ula $root -part xc7a35ticsg324-1L} msg]
if {[file exists $srcs]} { file delete -force $srcs }
file rename $aside $srcs
if {$failed} { error $msg }
set_property target_language VHDL [current_project]
set_property simulator_language VHDL [current_project]

# Board files are optional: the pins come from the XDC
set board [get_board_parts -quiet -latest_file_version {*arty-a7-35:*}]
if {$board ne ""} {
    set_property board_part $board [current_project]
}

# ---- Design sources ---------------------------------------------------------
add_files -norecurse -fileset sources_1 [glob $ula/sources_1/new/*.vhd]
foreach f {T80_Pack T80_Reg T80_ALU T80_MCode T80 T80pa} {
    add_files -norecurse -fileset sources_1 $t80/$f.vhd
}
set own [glob -nocomplain $srcs/sources_1/new/*.vhd]
if {[llength $own]} { add_files -norecurse -fileset sources_1 $own }

# 14 MHz clock IP: this project gets its own copy, so that Vivado never writes
# inside the submodule
set xci $srcs/sources_1/ip/clk_wiz_14/clk_wiz_14.xci
if {[file exists $xci]} {
    add_files -norecurse -fileset sources_1 $xci
} else {
    import_ip -files $ula/sources_1/ip/clk_wiz_14/clk_wiz_14.xci
}

# ---- Testbenches ------------------------------------------------------------
add_files -norecurse -fileset sim_1 $ula/sim_1/new/ula_tb.vhd
set own [glob -nocomplain $srcs/sim_1/new/*.vhd]
if {[llength $own]} { add_files -norecurse -fileset sim_1 $own }

set_property file_type {VHDL 2008} [get_files *.vhd]

# One ula_build_pkg per flow: NOR gates in simulation, flip-flops in synthesis
set_property used_in_synthesis  false [get_files *ula_build_pkg_sim.vhd]
set_property used_in_simulation false [get_files *ula_build_pkg_fpga.vhd]

# ---- Constraints ------------------------------------------------------------
add_files -norecurse -fileset constrs_1 $srcs/constrs_1/new/arty_a7_35.xdc
add_files -norecurse -fileset constrs_1 $ula/arty_35/new/ula_clocks.xdc
set_property SCOPED_TO_REF ula [get_files *ula_clocks.xdc]

# ---- Tops and run settings --------------------------------------------------
# ula_clocks.xdc names cells by their path, so synthesis must keep the hierarchy
set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY none [get_runs synth_1]
set_property top arty_top [get_filesets sources_1]
set_property top ula_tb   [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "zx_ula.xpr created: synthesis top arty_top, simulation top ula_tb."
