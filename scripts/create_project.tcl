source [file join [file dirname [info script]] common.tcl]
create_project -force hybrid_modmul [file join $ROOT build vivado] -part $PART
set_property target_language Verilog [current_project]
add_files -norecurse $RTL
set_property top hybrid_modmul_1024 [get_filesets sources_1]
add_files -fileset constrs_1 -norecurse constraints/core_ooc.xdc
add_files -fileset sim_1 -norecurse sim/tb_hybrid_modmul.sv
set_property include_dirs [list $ROOT] [get_filesets sim_1]
set_property top tb_hybrid_modmul [get_filesets sim_1]
set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Project ready. Run scripts/simulate.tcl for the self-checking simulation."
puts "Use scripts/synth.tcl for out-of-context core synthesis."
