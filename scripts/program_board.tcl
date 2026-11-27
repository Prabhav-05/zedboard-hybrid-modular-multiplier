# Program the ZedBoard PL over JTAG with build/zedboard_selftest_rowsN.bit
# (N from environment variable HYBRID_ROWS, default 1).
# Configuration is volatile: power-cycling the board clears it.
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set ROWS 1
if {[info exists ::env(HYBRID_ROWS)]} {set ROWS $::env(HYBRID_ROWS)}
set bit [file join $ROOT build zedboard_selftest_rows$ROWS.bit]
if {![file isfile $bit]} {error "Missing bitstream: $bit. Run scripts/build_board.tcl first."}
open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set device [lindex [get_hw_devices -filter {PART =~ xc7z020*}] 0]
if {$device eq ""} {error "No xc7z020 device found on the JTAG chain."}
current_hw_device $device
set_property PROGRAM.FILE $bit $device
set ltx [file join $ROOT build zedboard_selftest_rows$ROWS.ltx]
if {[file isfile $ltx]} {set_property PROBES.FILE $ltx $device}
program_hw_devices $device
refresh_hw_device $device
puts "PROGRAMMED: $device with $bit"
puts "DONE_PIN: [get_property REGISTER.CONFIG_STATUS.BIT14_DONE_PIN $device]"
puts "CONFIG_STATUS: [get_property REGISTER.CONFIG_STATUS $device]"
close_hw_target
disconnect_hw_server
close_hw_manager
