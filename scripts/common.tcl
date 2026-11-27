# Shared source ordering and paths. No board-store download is required.
set ROOT [file normalize [file join [file dirname [info script]] ..]]
cd $ROOT
set PART xc7z020clg484-1
set RTL [list generated/hybrid_constants_pkg.sv rtl/wide_add.sv rtl/row_mul.sv \
    rtl/product_stage.sv rtl/folding_stage.sv rtl/table_fine_stage.sv \
    rtl/hybrid_modmul_1024.sv]
# Rows per cycle in stages A and B: 1 (86 DSPs) or 2 (172 DSPs).
# Override with environment variable HYBRID_ROWS before sourcing a script.
set ROWS 1
if {[info exists ::env(HYBRID_ROWS)]} {set ROWS $::env(HYBRID_ROWS)}
if {$ROWS != 1 && $ROWS != 2} {error "HYBRID_ROWS must be 1 or 2"}
file mkdir build reports
