![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# 8-bit Pipelined CPU

An 8-bit CPU with a custom ISA, loaded over SPI, in one Tiny Tapeout tile (sky130, 50 MHz).

[Full report](https://docs.google.com/document/d/1Q6nR3YrPbmFDihuIRWdr4z1V7DFoN8YH-r-qDlGMmZo/edit) | [Datasheet and SPI commands](docs/info.md) | [3D viewer](https://andydliu25.github.io/IEEE-DT-Capstone/)

## Architecture

- **Pipeline:** 3 stages (IF, ID, EX), with write back at the end of EX
- **Storage:** 4 registers, 4 instruction slots (IMEM) and 4 data words (DMEM), all 8 bits
- **Hazards:** EX results are forwarded to ID, so there are no stalls. A taken jump flushes 2 instructions.
- **Modes:** LOAD (write the program over SPI), RUN (execute), DONE (read the results back)

## ISA

Instructions are 8 bits: opcode in `[7:4]`, operands in `[3:0]`. `Rd` is both a source and the destination.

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

Immediates are zero-extended. Jump offsets are signed. NOP is `0x83`.

## SPI

Mode 0, MSB first. Each transaction is a command byte, then a data byte.

| Command | Action |
|---|---|
| `0x80`-`0x83` | write IMEM slot 0-3 |
| `0x90`-`0x93` | write DMEM word 0-3 |
| `0xB0`, data `0x01` | START |
| `0x10`-`0x13` | read DMEM word 0-3 |
| `0x20`-`0x23` | read R0-R3 |
| `0x30` | read status: `{2'b00, pc[1:0], lt, eq, done, running}` |

Pins: `uio[0]` CS_n, `uio[1]` MOSI, `uio[2]` MISO, `uio[3]` SCLK. `uo_out` shows the status byte.

SCLK is sampled with `clk`, so `clk` has to be at least 2x faster to see each SCLK edge. Ours supports SCLK up to `clk`/8.

## Verification

| Test | Result |
|---|---|
| CPU regression: 12 programs against a C++ reference model, with assertions | 53 of 53 checks pass, 71% functional coverage |
| SPI slave, memories, and both together | all 3 testbenches pass |
| cocotb, on RTL and gate-level netlist | pass |

Run the SPI and memory tests with `bash src/spi_verification/run_verification.sh` (needs Icarus Verilog).

## PnR and STA

| Metric | Value |
|---|---|
| Setup / hold violations | 0 / 0 at all 9 corners |
| WNS / TNS / FEPs | 0 / 0 / 0 |
| Worst setup slack | +12.75 ns (SS corner, 20 ns clock) |
| Worst hold slack | +0.103 ns (FF corner) |
| Max clock | about 138 MHz |
| Area | 12,975 µm², 78.7% of the core |
| Hold buffers | 138 |
| Power | 0.99 mW (typical corner, 50 MHz) |

**Hold buffers:** 32 in data memory, 32 in the register file, 31 in instruction memory, and 43 in the pipeline, control and SPI. Most are on flops that hold their value through a short loop from Q back to D, which is fast enough to violate hold.

**ALU (red) and instruction memory (blue):**

![ALU in red and instruction memory in blue in the 3D viewer](docs/gds_alu_imem.jpg)

## Source layout

| Path | Contents |
|---|---|
| `src/project.sv` | top level: pins and status byte |
| `src/cpu/` | CPU and mode control |
| `src/spi_slave/` | SPI slave |
| `src/cpu_verification/`, `src/spi_verification/` | testbenches |
| `test/` | cocotb test |
