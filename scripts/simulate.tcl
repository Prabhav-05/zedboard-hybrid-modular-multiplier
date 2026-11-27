# Run in Vivado Tcl Console or vivado -mode batch -source scripts/simulate.tcl
source [file join [file dirname [info script]] create_project.tcl]
set simbase [file join $ROOT build vivado hybrid_modmul.sim sim_1 behav]
# Vivado 2017.2 runs in behav; later releases run in behav/xsim.
# Stage the same inputs in both locations BEFORE launch: readmemh executes at t=0.
set simdirs [list $simbase [file join $simbase xsim]]
set_property generic ROWS_PER_CYCLE=$ROWS [get_filesets sim_1]
set required [list residue_rom.mem correction_rom.mem vectors_x.mem vectors_y.mem \
    vectors_product.mem vectors_fold1.mem vectors_fold2.mem vectors_fold3.mem \
    vectors_coarse.mem vectors_result.mem]
foreach name $required {
    set path [file join $ROOT generated $name]
    if {![file isfile $path] || ![file readable $path] || [file size $path] == 0} {
        error "Missing or empty simulation input: $path. Extract the complete USB package."
    }
}
foreach simdir $simdirs {
    file mkdir [file join $simdir generated] [file join $simdir reports]
    foreach path [glob -directory [file join $ROOT generated] *] {
        if {[file isfile $path]} {
            file copy -force $path [file join $simdir generated [file tail $path]]
        }
    }
    file delete -force [file join $simdir reports rtl_results.json]
}
file delete -force [file join $ROOT reports rtl_results.json]
puts "Simulation inputs staged for both Vivado 2017.2 and newer run directories."
launch_simulation -simset sim_1 -mode behavioral
log_wave /tb_hybrid_modmul/clk
log_wave /tb_hybrid_modmul/reset
log_wave /tb_hybrid_modmul/in_valid
log_wave /tb_hybrid_modmul/in_ready
log_wave /tb_hybrid_modmul/out_valid
log_wave /tb_hybrid_modmul/out_ready
log_wave /tb_hybrid_modmul/result
log_wave /tb_hybrid_modmul/dut/stage_a_active
log_wave /tb_hybrid_modmul/dut/stage_b_active
log_wave /tb_hybrid_modmul/dut/stage_c_active
run all
close_sim
cd $ROOT
set passfile ""
foreach simdir $simdirs {
    set candidate [file join $simdir reports rtl_results.json]
    if {[file exists $candidate]} {set passfile $candidate}
}
if {$passfile == ""} {
    error "Simulation did not produce a PASS report. Inspect the xsim log."
}
set handle [open $passfile r]
set summary [read $handle]
close $handle
if {![regexp {"status"[[:space:]]*:[[:space:]]*"PASS"} $summary]} {
    error "Simulation report does not contain PASS. Inspect the xsim log."
}
file copy -force $passfile [file join $ROOT reports rtl_results.json]
puts "PASS report: reports/rtl_results.json"
puts "Actual simulation report directory: [file dirname $passfile]"
