# 1024-bit hybrid modular multiplier on ZedBoard

A SystemVerilog accelerator for `Q = (X × Y) mod M` on the ZedBoard's Zynq-7020 FPGA. It accepts two unsigned 1024-bit operands, uses a fixed 1024-bit modulus, and returns a 1024-bit remainder in `[0, M)`. Two configurations trade DSP use for throughput. Both met routed timing at 50 MHz and passed the 16-vector self-test on the physical board.

![Three-stage modular multiplier pipeline](docs/architecture.png)

## Architecture

| Stage | Datapath |
|---|---|
| **A — Multiply** | Builds the full 2048-bit product. Each row multiplies one 16-bit word by a 1024-bit operand using 43 parallel 16 × 24-bit DSP tiles. Carry-save accumulation combines the partial products, and a chunked wide adder resolves the final sum. |
| **B — Fold** | Uses a separate row multiplier to perform three dependent reductions, shrinking 2048 → 1537 → 1282 → 1154 bits. Each fold replaces the high-part weight with its precomputed residue modulo M. The engine incorporates the low part during the same pass. |
| **C — Reduce and correct** | Reads two weighted 1024-bit residues per clock from a wide dual-port ROM. It accumulates the residues with the low part, then chooses between two parallel candidate subtractions to produce the canonical remainder. |

Ready/valid handshakes let the stages work on different transactions concurrently and hold outputs stable under backpressure. `ROWS_PER_CYCLE=1` selects Phase 1. `ROWS_PER_CYCLE=2` selects Phase 2 and doubles the DSP row lanes in A and B.

## Results

| Metric | Phase 1 · one row/clock | Phase 2 · two rows/clock |
|---|---:|---:|
| RTL busy cycles, A / B / C | 67 / 66 / 22 | 35 / 38 / 22 |
| Simulated cycles per result | 67.91 | 38.96 |
| First-result latency, simulated | 158 cycles | 98 cycles |
| Estimated throughput at 50 MHz | ~736,000 results/s | ~1.28 million results/s |
| Routed DSPs (of 220) | 86 | 172 |
| Routed LUTs (of 53,200) | 32,024 | 38,175 |
| Routed flip-flops | 23,724 | 23,708 |
| Routed block RAM tiles | 54 | 54 |
| Routed worst setup / hold slack at 50 MHz | +2.050 / +0.018 ns | +0.757 / +0.006 ns |
| RTL / physical board cases passed | 1,121 / 16 | 1,121 / 16 |

Phase 2 provides about **1.74×** the throughput of Phase 1 at the same clock. Throughput is calculated from the RTL cycle counts and routed clock frequency. The hardware test checks functionality on the board. See [the verification notes](docs/verification.md) and [lab reports](reports/).

## Run the RTL tests

Preserve the directory structure after cloning or extracting. The checked-in `generated/` files let Vivado run without Python. The verified lab toolchain was **Vivado 2020.1 on Windows** with Zynq-7000 support.

From Command Prompt at the repository root:

```bat
scripts\run_xsim.cmd 1
scripts\run_xsim.cmd 2
```

The launcher defaults to `C:\Xilinx\Vivado\2020.1\settings64.bat`. Pass the path to your installation as a second argument if needed. Each run writes a phase-specific JSON result and XSim log under `reports/`. Look for `PASS: 1121 transactions`.

The Python reference and Tcl staging tests can also run without Vivado. The latter uses mocked Vivado commands and requires `tclsh`.

```sh
python3 tests/test_reference.py
python3 tests/test_vivado_staging.py
```

To regenerate the fixed modulus, folding constants, ROM images, and test vectors:

```sh
python3 scripts/generate.py
```

The modulus is selected at build time. A different modulus requires regenerating its constants and tables and rebuilding the design.

## Build and run on the board

Target device: `xc7z020clg484-1`. The board top is `zedboard_selftest`. The clocking IP derives 50 MHz from the ZedBoard's 100 MHz oscillator.

In the Vivado Tcl Console, change to the repository root and select the phase:

```tcl
set ::env(HYBRID_ROWS) 2
source scripts/build_board.tcl
```

Set `HYBRID_ROWS` to `1` for Phase 1. The script generates the Clocking Wizard IP, synthesizes and routes the design, writes reports, and saves the bitstream to `build/zedboard_selftest_rows2.bit` (or `rows1.bit` for Phase 1). For core-only synthesis, use `scripts/synth.tcl` in a fresh Vivado session.

Program the selected bitstream over JTAG using Vivado Hardware Manager. The wrapper automatically streams its 16 stored test cases through the multiplier. **LD0 on** indicates clock lock, **LD1 on** indicates all cases matched, **LD2 on** indicates failure, and **LD3** is the heartbeat.

### Integrate the core

Instantiate `rtl/hybrid_modmul_1024.sv` for designs that supply operands externally. Drive `x`, `y`, and `in_valid`; an input transfers when `in_valid && in_ready` at a rising clock edge. An output transfers when `out_valid && out_ready`. The active-high synchronous `reset` cancels pending transactions.

| Directory | Purpose |
|---|---|
| `rtl/` | Datapath, stage controllers, and board wrapper |
| `generated/` | Constants, ROM initialization images, and golden vectors |
| `sim/`, `tests/` | SystemVerilog testbenches and software reference checks |
| `constraints/`, `scripts/` | Vivado build and simulation entry points |
| `docs/`, `reports/` | Architecture and recorded verification evidence |

## Credits

ECE F376 Design Project, BITS Pilani Hyderabad Campus. Project team: **Prabhav Sudhindra Uppoor and Ojas Srivastava**, supervised by **Prof. Kanika Monga**.

The reduction method is adapted from Gribok, Langhammer, and Pasca, [*FPGA Modular Multipliers using Hybrid Reduction Techniques*](https://hal.science/hal-04673406v1), FPL 2024. Board pin mappings are based on the [Digilent ZedBoard constraints](https://github.com/Digilent/digilent-xdc).
