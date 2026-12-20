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

Fill in from the latest `gds` run on `main`:

| Metric | Value |
|---|---|
| Worst setup slack (all corners) | |
| Worst hold slack (all corners) | |
| Max clock (1 / (20 ns - worst setup slack)) | |
| Utilization / cell area | |
| Power (nom_tt) | |
