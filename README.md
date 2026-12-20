![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# 8-bit Pipelined CPU

Team Lucky Charms, IEEE at UCLA Digital Tapeout (Fall 2026 capstone).

An 8-bit CPU with a custom ISA in one Tiny Tapeout tile (sky130, 1x1, 50 MHz). Programs and data are loaded over SPI, the CPU runs them, and the results are read back over SPI.

- Datasheet (ISA, SPI commands, how to test): [docs/info.md](docs/info.md)

## Architecture

- **Pipeline:** 3 stages, IF | ID | EX. Every result, loads included, is written back at the end of EX.
- **Storage:** 4 registers (R0-R3), 4 instruction slots (IMEM), 4 data words (DMEM), all 8 bits.
- **Hazards:** EX-to-ID forwarding, so dependent instructions never stall (loads included). A taken JE/JL resolves in EX and flushes the 2 younger instructions.
- **Control:** an SPI slave (mode 0) writes IMEM/DMEM, sends START and reads back registers, DMEM and status. `mode_ctrl` moves between LOAD, RUN and DONE.
- **Pins:** `uio[0..3]` = SPI cs_n, mosi, miso, sclk. `uo_out` = status byte `{2'b00, pc[1:0], lt, eq, done, running}`.

## Source layout

| Path | Contents |
|---|---|
| `src/project.sv` | Top level `tt_um_dt_processor`: pins, status byte |
| `src/cpu/` | `cpuTop`, `pipelined_datapath`, `hazard_unit`, `alu`, `instruction_decoder`, `program_counter`, `regFile`, `memFile`, `instructFile`, `mode_ctrl`, `cpuPkg` |
| `src/spi_slave/` | SPI synchronizers, shift register, command decode |
| `src/spi_verification/` | SPI and memory testbenches, `run_verification.sh` |
| `src/cpu_verification/` | CPU verification environment (in progress) |
| `test/` | cocotb test used by the `test` and `gl_test` workflows |
| `src/config.json` | LibreLane settings for the GDS flow |

## Verification

```sh
bash src/spi_verification/run_verification.sh   # SPI slave, memory files, SPI/memory integration
cd test && make -B                              # cocotb RTL test (needs test/requirements.txt)
```

## Physical design

The `gds` workflow hardens the design with LibreLane on every push. Results are on the run's Summary page and in the `GDS_logs` artifact (sign-off timing in `runs/wokwi/*-openroad-stapostpnr/summary.rpt`).

Results from the `gds` run on `main` (commit `04b1116`, sky130A, `sky130_fd_sc_hd`, 1x1 tile, 50 MHz). DRC, LVS and the antenna check all pass.

| Metric | Value |
|---|---|
| Worst setup slack (all corners) | +10.12 ns (max_ss_100C_1v60) |
| Worst hold slack (all corners) | +0.106 ns (min_ff_n40C_1v95) |
| Setup / hold violations | 0 / 0 at all 9 corners |
| Max clock (1 / (20 ns - worst setup slack)) | about 101 MHz |
| Utilization / cell area | 81.0% / 13,357 µm² of a 16,493 µm² core |
| Power (nom_tt) | 1.00 mW |

### Timing by corner

| Corner | Worst setup slack (ns) | Worst hold slack (ns) |
|---|---|---|
| nom_tt_025C_1v80 | 12.92 | 0.341 |
| nom_ss_100C_1v60 | 10.30 | 0.877 |
| nom_ff_n40C_1v95 | 13.87 | 0.107 |
| min_tt_025C_1v80 | 13.00 | 0.336 |
| min_ss_100C_1v60 | 10.50 | 0.869 |
| min_ff_n40C_1v95 | 13.92 | 0.106 |
| max_tt_025C_1v80 | 12.84 | 0.347 |
| max_ss_100C_1v60 | 10.12 | 0.888 |
| max_ff_n40C_1v95 | 13.81 | 0.108 |

The critical setup path runs from `running` in `mode_ctrl` to an IMEM bit in `instructFile` (`iFile[11]`), through its write-enable mux.

### Area and cells

Die 161.00 x 111.52 µm (17,955 µm²).

| Cell type | Count | Area (µm²) |
|---|---|---|
| Flip-flops | 177 | 4,651 |
| Logic gates | 462 | 5,105 |
| Timing repair buffers | 211 | 2,053 |
| Clock tree buffers | 64 | 1,159 |
| Inverters | 20 | 75 |
| Buffers | 5 | 25 |
| Tap cells | 225 | 282 |
| Antenna diodes | 3 | 8 |
| Total (without 1,037 fill cells) | 1,167 | 13,357 |

Of the 211 timing repair buffers, 146 fix hold (101 of them on a flop's own enable feedback path in the memory and register arrays), 61 fix fanout and slew on 16 nets, and 4 buffer the inputs.

### Routing and clock tree

| Metric | Value |
|---|---|
| Global routing usage | 47.1%, 0 overflow |
| Usage by layer | met1 64.6%, met2 62.0%, met3 31.0%, met4 8.7% |
| Detailed routing violations | 0 |
| Wire length / vias | 32,821 µm / 7,441 |
| Clock tree | 49 buffers (plus 15 dummy loads) driving 177 flops |
| Worst IR drop | 0.081 mV |

### Power (nom_tt_025C_1v80, 50 MHz)

| Group | Power (mW) | Share |
|---|---|---|
| Clock tree | 0.563 | 56.1% |
| Flip-flops | 0.387 | 38.5% |
| Logic | 0.054 | 5.4% |
| Leakage | 0.000008 | 0.0% |
| Total | 1.003 | 100% |

The flow also reports 142 max-slew and 2 max-cap warnings at the slow corners. They do not fail sign-off.

The earlier 4-stage version (branch `4-Stage-Pipelined-Processor`) placed at about 90% utilization and could not route (1,153 global routing overflow), which is why `main` uses 3 stages.
