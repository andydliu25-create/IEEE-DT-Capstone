![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# 8-bit Pipelined CPU

An 8-bit CPU with a custom ISA in one Tiny Tapeout tile (sky130, 50 MHz). A microcontroller loads a program and its data over SPI, starts the CPU, and reads the results back over SPI once it finishes.

[Full report](https://docs.google.com/document/d/1Q6nR3YrPbmFDihuIRWdr4z1V7DFoN8YH-r-qDlGMmZo/edit) | [Datasheet and SPI commands](docs/info.md) | [3D viewer](https://andydliu25.github.io/IEEE-DT-Capstone/)

## Architecture

- **Pipeline:** 3 stages (IF, ID, EX), with write back at the end of EX
- **Storage:** 4 registers, 4 instruction slots (IMEM) and 4 data words (DMEM), all 8 bits
- **Hazards:** EX results are forwarded to ID, so dependent instructions never stall. Jumps are predicted not taken, and a taken jump flushes the 2 younger instructions.
- **Modes:** LOAD (write the program over SPI), RUN (execute), DONE (read the results back). IMEM and DMEM writes are ignored during RUN.

A program ends when slot 3 finishes without a taken jump, so a 4-instruction program with no taken jump takes 6 cycles. Our first version had 4 stages, but it filled about 90% of the tile and could not route. Merging write back into EX made it fit.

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

- **Register and immediate pairs:** `ADD` to `XOR` and `ADDI` to `XORI` share the low 3 opcode bits, and the top bit picks register or immediate. This keeps the decoder small.
- **Immediates** are 2 bits and zero-extended. Larger constants are loaded into DMEM over SPI and read with `LW`.
- **Jump offsets** are signed. The PC is 2 bits, so any of the 4 slots can be reached.
- **NOP** is `0x83`. IMEM slots reset to it, so short programs are already padded.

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

SCLK is sampled with `clk` instead of being used as a clock, so the whole chip has one clock domain. `clk` has to be at least 2x faster to see SCLK both low and high. Ours supports SCLK up to `clk`/8, which leaves time for the synchronizers and for loading the readback byte.

## Verification

| Test | Result |
|---|---|
| CPU regression: 12 programs against a C++ reference model, with assertions | 53 of 53 checks pass, 71% functional coverage |
| SPI slave, memories, and both together | all 3 testbenches pass |
| cocotb, on RTL and gate-level netlist | pass |

The CPU regression compares every finished instruction with the reference model. The coverage gaps are mostly operand and memory address combinations.

Run the SPI and memory tests with `bash src/spi_verification/run_verification.sh` (needs Icarus Verilog).

## PnR and STA

Results are from the `gds` action (LibreLane, 9 timing corners).

| Metric | Value |
|---|---|
| Setup / hold violations | 0 / 0 at all 9 corners |
| WNS / TNS / FEPs | 0 / 0 / 0 |
| Worst setup slack | +12.75 ns (SS corner, 20 ns clock) |
| Worst hold slack | +0.103 ns (FF corner) |
| Max clock | about 138 MHz = 1 / (20 ns - 12.75 ns) |
| Area | 12,975 µm², 78.7% of the core |
| Hold buffers | 138 |
| Power | 0.99 mW (typical corner, 50 MHz) |

- **Setup:** the worst path goes from `running` to the `uo_out[0]` pin. The worst path inside the chip is a DMEM read forwarded into the ID/EX register, with 12.83 ns of slack.
- **Hold:** the worst path is an instruction memory bit looping back to itself through one mux.
- **Hold buffers:** 32 are in data memory, 32 in the register file, 31 in instruction memory, and 43 in the pipeline, control and SPI. Most are on flops that hold their value through a short loop from Q back to D, so the data can change too soon after the clock edge. All were added right after clock tree synthesis.
- **Power:** the clock tree uses 55%, flip-flops 39%, and logic 6%. This is the tool's estimate, not activity from a real program.

The 3D viewer from above, with the ALU in red and the instruction memory in blue. The ALU sits in the lower middle and right of the tile, and the instruction memory is spread across the top.

![ALU in red and instruction memory in blue in the 3D viewer](docs/gds_alu_imem.jpg)

## Source layout

| Path | Contents |
|---|---|
| `src/project.sv` | top level: pins and status byte |
| `src/cpu/` | CPU and mode control |
| `src/spi_slave/` | SPI slave |
| `src/cpu_verification/`, `src/spi_verification/` | testbenches |
| `test/` | cocotb test |
