# Core-only synthesis. Wide arithmetic ports are NOT physical board pins.
source [file join [file dirname [info script]] common.tcl]
create_project -in_memory -part $PART
read_verilog -sv $RTL
read_xdc constraints/core_ooc.xdc
synth_design -top hybrid_modmul_1024 -part $PART -mode out_of_context \
    -generic ROWS_PER_CYCLE=$ROWS
set tag "rows$ROWS"
report_utilization -hierarchical -file reports/core_synth_utilization_$tag.rpt
report_utilization -file reports/core_synth_utilization_summary_$tag.rpt
report_timing_summary -file reports/core_synth_timing_$tag.rpt
report_drc -file reports/core_synth_drc_$tag.rpt
write_checkpoint -force build/core_synth_$tag.dcp
puts "Synthesis finished for ROWS_PER_CYCLE=$ROWS. Reports do not prove routed board timing."
