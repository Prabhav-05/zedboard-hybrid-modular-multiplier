# Verification evidence

Both configurations were run in Vivado XSim 2020.1. The 1,121 cases per phase comprise 121 directed operand pairs and 1,000 seeded random pairs. The testbench compares the full product, each fold, the coarse sum and the final result with Python-generated reference values. It checks transaction order, simultaneous stage activity, stable stalled outputs, reset cancellation and both final correction branches.

Both routed designs met the 50 MHz constraints on the XC7Z020. Each was programmed over JTAG and passed the 16-vector self-test on a physical ZedBoard. Phase 1 also passed a post-synthesis functional netlist simulation. A separate SDF timing simulation produced no completed result. Reported throughput is derived from RTL cycle counts at 50 MHz. Neither throughput nor power was physically measured.

| Stage | Phase 1 LUTs / FFs / DSPs | Phase 2 LUTs / FFs / DSPs |
|---|---:|---:|
| A | 11,856 / 7,161 / 43 | 15,199 / 7,147 / 86 |
| B | 8,477 / 6,853 / 43 | 11,283 / 6,851 / 86 |
| C | 11,199 / 7,436 / 0 | 11,201 / 7,436 / 0 |

All 54 BRAM tile equivalents are in Stage C (53 RAMB36 and 2 RAMB18 primitives). Whole-board numbers use the report's top-level hierarchy row. Utilization, timing and power reports in [reports](../reports/) have the local workstation header omitted. Power entries are Vivado vectorless estimates.

The included JSON files and reports are from the recorded lab runs. Re-running tests will generate local result files.
