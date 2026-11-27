# Optional board build after behavioral verification.
# Set environment HYBRID_ILA=1 before running to include result/expected probes.
source [file join [file dirname [info script]] common.tcl]
create_project -in_memory -part $PART
set_property target_language Verilog [current_project]
read_verilog -sv $RTL
set enable_ila [expr {[info exists ::env(HYBRID_ILA)] && $::env(HYBRID_ILA) == "1"}]
if {$enable_ila} {
    read_verilog -sv -define HYBRID_ILA rtl/zedboard_selftest.sv
} else {
    read_verilog -sv rtl/zedboard_selftest.sv
}
read_xdc constraints/zedboard.xdc
# Outputs are tagged by ROWS so both settings can be built side by side.
set tag "rows$ROWS"
set ipdir [file join $ROOT build board_ip_$tag]
file delete -force $ipdir
file mkdir $ipdir
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 \
    -module_name hybrid_clock -dir $ipdir
set_property -dict [list CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {50.000} CONFIG.USE_RESET {true} \
    CONFIG.USE_LOCKED {true} CONFIG.RESET_TYPE {ACTIVE_HIGH}] [get_ips hybrid_clock]
generate_target all [get_ips hybrid_clock]
synth_ip [get_ips hybrid_clock]
if {$enable_ila} {
    create_ip -name ila -vendor xilinx.com -library ip -version 6.2 \
        -module_name hybrid_ila -dir $ipdir
    set_property -dict [list CONFIG.C_NUM_OF_PROBES {3} CONFIG.C_DATA_DEPTH {1024} \
        CONFIG.C_PROBE0_WIDTH {1024} CONFIG.C_PROBE1_WIDTH {1024} \
        CONFIG.C_PROBE2_WIDTH {8}] [get_ips hybrid_ila]
    generate_target all [get_ips hybrid_ila]
    synth_ip [get_ips hybrid_ila]
}
# Non-project implementation keeps the generated ROM paths rooted here.
synth_design -top zedboard_selftest -part $PART -generic ROWS_PER_CYCLE=$ROWS
report_utilization -hierarchical -file reports/board_synth_utilization_$tag.rpt
opt_design
place_design
phys_opt_design
route_design
report_utilization -hierarchical -file reports/board_routed_utilization_$tag.rpt
report_timing_summary -check_timing_verbose -file reports/board_routed_timing_$tag.rpt
report_drc -file reports/board_routed_drc_$tag.rpt
write_checkpoint -force build/board_routed_$tag.dcp
set paths [get_timing_paths -delay_type max -max_paths 1]
if {[llength $paths] == 0 || [get_property SLACK [lindex $paths 0]] < 0} {
    error "Routed setup timing has not passed; inspect board_routed_timing_$tag.rpt."
}
set holdpaths [get_timing_paths -delay_type min -max_paths 1]
if {[llength $holdpaths] == 0 || [get_property SLACK [lindex $holdpaths 0]] < 0} {
    error "Routed hold timing has not passed; inspect board_routed_timing_$tag.rpt."
}
if {[llength [get_drc_violations -quiet -filter {SEVERITY == Error}]] > 0} {
    error "Routed design has DRC errors; inspect board_routed_drc_$tag.rpt."
}
write_bitstream -force build/zedboard_selftest_$tag.bit
if {$enable_ila} {
    write_debug_probes -force build/zedboard_selftest_$tag.ltx
}
puts "Routed build finished. Hardware programming/testing is still required."
