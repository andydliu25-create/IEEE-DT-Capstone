![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# 8-bit Pipelined CPU

Team Lucky Charms (Aaron Pham, Andy Liu, Dennis Zhao, Madhavenshu Dayal, Yul Han), IEEE at UCLA Digital Tapeout, Fall 2026 capstone.

An 8-bit CPU with a custom ISA in one Tiny Tapeout tile (sky130, 1x1, 50 MHz). A microcontroller loads a program and data over SPI, the CPU runs it, and the results are read back over SPI.

- **Full report:** [IEEE Digital Tapeout Fall 2026 Capstone Plan](https://docs.google.com/document/d/1Q6nR3YrPbmFDihuIRWdr4z1V7DFoN8YH-r-qDlGMmZo/edit) (ISA, SPI slave, verification, physical design)
- **Datasheet:** [docs/info.md](docs/info.md)
- **3D viewer:** [andydliu25.github.io/IEEE-DT-Capstone](https://andydliu25.github.io/IEEE-DT-Capstone/)

| Requirement | This design |
|---|---|
| One tile (161 x 111.5 µm) | 161.00 x 111.52 µm, 78.7% of the core used |
| 8-bit instructions and data | yes |
| SPI slave with load and execute modes | `spi_slave` and `mode_ctrl` (LOAD, RUN, DONE) |
| ADD, SUB, AND, OR, XOR | yes, plus immediates, shifts, compare, branches, load/store |
| At least 4 instructions per load | 4 slots, and backward jumps can reuse them |
| 50 MHz | 50 MHz, max about 138 MHz |
| Timing at all corners | 0 setup and 0 hold violations at all 9 corners |

## Architecture

- **Pipeline:** 3 stages, IF, ID and EX. Every result, loads included, is written back at the end of EX.
- **Storage:** 4 registers (R0-R3), 4 instruction slots (IMEM) and 4 data words (DMEM), all 8 bits.
- **Hazards:** the EX result is forwarded to ID, so dependent instructions never stall. Jumps resolve in EX, and a taken jump flushes the 2 younger instructions.
- **Control:** `mode_ctrl` starts in LOAD, goes to RUN on START, and goes to DONE when slot 3 finishes without a taken jump. IMEM and DMEM writes are ignored during RUN.

A 4-instruction program with no taken jump finishes in 6 cycles. The first version had 4 stages, but it filled about 90% of the tile and could not route, so we merged write back into EX (the old version is on the `4-Stage-Pipelined-Processor` branch).

## ISA

Every instruction is 8 bits: the opcode is in `[7:4]` and the operands are in `[3:0]`. The format is two-address, so `Rd` is both a source and the destination.

| Instruction | Opcode | `[3:2]` | `[1:0]` | Operation |
|---|---|---|---|---|
| `CMP Ra, Rb` | `0000` | Ra | Rb | EQ = (Ra == Rb), LT = (Ra < Rb, signed) |
| `ADD Rd, Rs` | `0001` | Rd | Rs | Rd = Rd + Rs |
| `SUB Rd, Rs` | `0010` | Rd | Rs | Rd = Rd - Rs |
| `AND Rd, Rs` | `0011` | Rd | Rs | Rd = Rd & Rs |
| `OR Rd, Rs` | `0100` | Rd | Rs | Rd = Rd \| Rs |
| `XOR Rd, Rs` | `0101` | Rd | Rs | Rd = Rd ^ Rs |
| `JE offset` | `0110` | offset | offset | if EQ: PC = PC + 1 + offset |
| `JL offset` | `0111` | offset | offset | if LT: PC = PC + 1 + offset |
| `SHIFT Rd, mode` | `1000` | Rd | mode | `00` left, `01` logical right, `10` arithmetic right, `11` NOP |
| `ADDI Rd, imm` | `1001` | Rd | imm | Rd = Rd + imm |
| `SUBI Rd, imm` | `1010` | Rd | imm | Rd = Rd - imm |
| `ANDI Rd, imm` | `1011` | Rd | imm | Rd = Rd & imm |
| `ORI Rd, imm` | `1100` | Rd | imm | Rd = Rd \| imm |
| `XORI Rd, imm` | `1101` | Rd | imm | Rd = Rd ^ imm |
| `LW Rd, Rm` | `1110` | Rd | Rm | Rd = DMEM[Rm] |
| `SW Rs, Rm` | `1111` | Rs | Rm | DMEM[Rm] = Rs |

- **Register and immediate pairs:** `ADD` to `XOR` and `ADDI` to `XORI` share the low 3 opcode bits. The top bit picks register (0) or immediate (1).
- **Immediates** are 2 bits, zero-extended. Bigger constants are loaded into DMEM over SPI and read with `LW`.
- **Jump offsets** are signed and use all of `[3:0]`. The PC is 2 bits and wraps, so any slot can be reached.
- **NOP** is `0x83`. It is also the reset value of every IMEM slot, so short programs are already padded.

## SPI

Mode 0, MSB first. Every transaction is 2 bytes while CS_n is low: a command byte, then a data byte. In the command, bit 7 is write (1) or read (0), bits `[5:4]` are the region and bits `[2:0]` are the index.

| Command | Action | Allowed in |
|---|---|---|
| `0x80`-`0x83` | write IMEM slot 0-3 | LOAD, DONE |
| `0x90`-`0x93` | write DMEM word 0-3 | LOAD, DONE |
| `0xB0`, data `0x01` | START | LOAD, DONE |
| `0x10`-`0x13` | read DMEM word 0-3 | LOAD, DONE |
| `0x20`-`0x23` | read R0-R3 | LOAD, DONE |
| `0x30` | read the status byte `{2'b00, pc[1:0], lt, eq, done, running}` | any state |

Pins: `uio[0]` = CS_n, `uio[1]` = MOSI, `uio[2]` = MISO, `uio[3]` = SCLK. `uo_out` always shows the status byte.

SCLK is sampled with `clk` through 2-flop synchronizers and is never used as a clock. `clk` has to see SCLK both low and high to find a rising edge, which is why the slave needs to be at least 2x faster than the master. Ours needs each SCLK phase to last at least 4 `clk` cycles (SCLK up to `clk`/8), which leaves time for the synchronizers and for loading the readback byte.

## Verification

| Test | What it covers | Result |
|---|---|---|
| CPU regression (`src/cpu_verification/`) | 12 directed programs against a C++ reference model, with assertions and coverage | 53 of 53 checks pass, 71.06% functional coverage |
| `tb_spi_slave` | SPI protocol, all 256 data values, cut-off transfers, SCLK speeds | pass |
| `tb_memory_files` | `regFile` and `memFile` on their own | pass |
| `tb_spi_memory_integration` | SPI slave, memories and `mode_ctrl` together | pass |
| `test/` (cocotb) | status byte after reset, on the RTL and on the gate-level netlist | pass |

SPI and memory tests (needs Icarus Verilog):

```sh
bash src/spi_verification/run_verification.sh
```

CPU regression (needs Verilator 5; we used 5.054):

```sh
cd src/cpu_verification
verilator --binary --timing --assert --coverage -Wno-fatal -Wno-lint -Wno-style \
  --top-module tb_top --Mdir /tmp/cpu_tb -CFLAGS "-x c++" \
  ../cpu/cpuPkg.sv cpu_dpi_pkg.sv \
  ../cpu/{alu,regFile,memFile,instructFile,program_counter,instruction_decoder,hazard_unit,pipelined_datapath,cpuTop}.sv \
  cpuInf.sv instruction_encoder.sv CPU_Program_Builder.sv cpu_retire_trans.sv \
  retire_monitor.sv cpu_scoreboard.sv tbEnv.sv cpu_assertions.sv tb_top.sv cpu_reference_model.c
(cd /tmp/cpu_tb && ./Vtb_top)
```

## PnR and STA

Results are from the `gds` action (LibreLane 3.0.14, sky130A, `sky130_fd_sc_hd`) on commit `845b181`. Commits after that only change comments, tests and docs, not the design. DRC, LVS and the antenna check all pass.

| Metric | Value |
|---|---|
| Clock target | 50 MHz (20 ns) |
| Setup / hold violations | 0 / 0 at all 9 corners |
| WNS / TNS / FEPs | 0 / 0 / 0 (no negative slack, no failing endpoints) |
| Worst setup slack | +12.75 ns (`max_ss_100C_1v60`) |
| Worst hold slack | +0.103 ns (`min_ff_n40C_1v95`) |
| Max clock | about 138 MHz = 1 / (20 ns - 12.75 ns) |
| Standard-cell area | 12,975 µm², 78.7% of the 16,493 µm² core |
| Max-slew / max-cap violations | 0 / 0 |
| Hold buffers | 138 |
| Power | 0.99 mW (`nom_tt`, 50 MHz) |

### Timing by corner

| Corner | Worst setup slack (ns) | Worst hold slack (ns) |
|---|---|---|
| `nom_tt_025C_1v80` | 14.13 | 0.322 |
| `nom_ss_100C_1v60` | 12.80 | 0.888 |
| `nom_ff_n40C_1v95` | 14.66 | 0.104 |
| `min_tt_025C_1v80` | 14.16 | 0.318 |
| `min_ss_100C_1v60` | 12.85 | 0.873 |
| `min_ff_n40C_1v95` | 14.68 | 0.103 |
| `max_tt_025C_1v80` | 14.09 | 0.327 |
| `max_ss_100C_1v60` | 12.75 | 0.904 |
| `max_ff_n40C_1v95` | 14.63 | 0.105 |

- **Setup (SS):** the worst path goes from `running` to the `uo_out[0]` pin, and its slack includes a 4 ns output delay. The worst path inside the chip is `running` → DMEM read → forwarding → `ex_opB[0]`, with 12.83 ns of slack.
- **Hold (FF):** the worst path is an IMEM bit (`iFile[0]`) looping back to itself through one mux.

### Hold buffers

| Location | Buffers |
|---|---|
| Data memory | 32 |
| Register file | 32 |
| Instruction memory | 31 |
| Pipeline, control and SPI | 43 |

- **Why:** 102 of the 138 are on flops that hold their value through a short loop from Q back to D. That path is so fast that the data can change too soon after the clock edge.
- **Before the buffers:** the worst hold slack was -0.054 ns, and 141 endpoints were under the flow's 0.1 ns margin.
- **When:** all of them were added right after clock tree synthesis. None were needed after global routing.
- **Cost:** 1,381 µm², or 8.4% of the core.

### Design implementation

![3D viewer from above, with the ALU in red and the instruction memory in blue](docs/gds_alu_imem.jpg)

This is the Tiny Tapeout 3D viewer from above, with the routing hidden and the two blocks colored in.

- **ALU:** 91 cells, 805 µm², in the lower middle and right of the tile. Synthesis flattens the design, so this is all the logic driven only by the ALU operands and select bits.
- **Instruction memory:** 32 flops (4 slots x 8 bits), 841 µm², spread across the top.

### Power

| Group (`nom_tt`, 50 MHz) | Power (mW) | Share |
|---|---|---|
| Clock tree | 0.547 | 55.1% |
| Flip-flops | 0.388 | 39.1% |
| Logic gates | 0.058 | 5.8% |
| Total | 0.993 | 100% |

Across corners it ranges from 0.79 mW (SS) to 1.16 mW (FF). This is the tool's estimate with its default switching activity, not activity from a real program.

## Source layout

| Path | Contents |
|---|---|
| `src/project.sv` | top level `tt_um_dt_processor`: pins and status byte |
| `src/cpu/` | the CPU: `cpuTop`, `pipelined_datapath` and the modules inside it, `mode_ctrl`, `cpuPkg` |
| `src/spi_slave/` | SPI synchronizers, shift register, command decode |
| `src/spi_verification/` | SPI and memory testbenches |
| `src/cpu_verification/` | CPU regression: testbench, reference model, assertions, coverage |
| `test/` | cocotb test used by the `test` and `gl_test` actions |
| `src/config.json` | LibreLane settings for the GDS flow |
| `docs/` | datasheet and images |
