<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

An 8-bit CPU with a custom ISA, loaded and run over SPI.

**Core.** 3-stage pipeline (IF, ID, EX) with 4 registers (R0-R3), 4 instruction slots (IMEM) and 4 data words (DMEM), all 8 bits. Every result, loads included, is written back at the end of EX. Hazards are handled in hardware: EX-to-ID forwarding, so dependent instructions never stall (loads included), and a 2-instruction flush on a taken jump (jumps resolve in EX). A program runs from slot 0 and ends when slot 3 completes without a taken jump.

**ISA.** Every instruction is 8 bits: opcode in `[7:4]`, operands in `[3:0]`.

| Instruction | Opcode | Operation |
|---|---|---|
| `ADD/SUB/AND/OR/XOR Rd, Rs` | `0001`-`0101` | `Rd <- Rd op Rs` |
| `ADDI/SUBI/ANDI/ORI/XORI Rd, imm` | `1001`-`1101` | `Rd <- Rd op imm` (2-bit imm, zero-extended) |
| `SHIFT Rd, mode` | `1000` | mode `00` left, `01` logical right, `10` arithmetic right, `11` NOP |
| `CMP Ra, Rb` | `0000` | set EQ and signed LT flags |
| `JE off` / `JL off` | `0110` / `0111` | if EQ / LT: `PC <- PC + 1 + off` (4-bit signed) |
| `LW Rd, Rm` | `1110` | `Rd <- DMEM[Rm]` |
| `SW Rs, Rm` | `1111` | `DMEM[Rm] <- Rs` |

Register fields are `[3:2]` (Rd/Ra/Rs) and `[1:0]` (Rs/Rb/Rm, or imm/mode).

**SPI.** Mode 0, MSB first. Each transaction is 2 bytes while CS is low: a command byte, then a data byte (the value for a write, `0x00` for a read; read data comes back on MISO during the second byte). Command byte: bit 7 = write, bits `[5:4]` = region, bits `[2:0]` = index.

| Command | Action |
|---|---|
| `0x80`-`0x83` | write IMEM slot 0-3 |
| `0x90`-`0x93` | write DMEM word 0-3 |
| `0xB0` | data bit 0 = 1 starts a run |
| `0x10`-`0x13` | read DMEM word 0-3 |
| `0x20`-`0x23` | read R0-R3 |
| `0x30` | read the status byte |

IMEM and DMEM writes are ignored while a program is running. Register and DMEM reads share the CPU read ports, so they are only valid while the CPU is stopped. The status byte can be read any time. SPI pins are synchronized to the system clock, so SCLK must be much slower than `clk` (each SCLK high/low phase at least 4 `clk` cycles).

**Status byte** (also driven on `uo_out`): `{2'b00, pc[1:0], lt, eq, done, running}`.

## How to test

1. Hold `rst_n` low, then release it. The status byte reads `0x00` (load mode).
2. Write the 4 instructions to `0x80`-`0x83`, and any starting data to `0x90`-`0x93`.
3. Write `0x01` to `0xB0` to start.
4. Poll the status byte (`0x30` over SPI, or `uo_out`) until `done` (bit 1) is 1.
5. Read the results: registers from `0x20`-`0x23`, data memory from `0x10`-`0x13`.

Example: `ADDI R1, 3` (`0x97`), `ADD R1, R1` (`0x15`), `SW R1, R0` (`0xF4`), `LW R2, R0` (`0xE8`) ends with R1 = R2 = `0x06` and DMEM[0] = `0x06`.

To run another program, write new instructions and start again. Registers and DMEM keep their values between runs; only reset clears them.

## External hardware

An SPI master, such as any microcontroller: `uio[0]` = CS (active low), `uio[1]` = MOSI, `uio[2]` = MISO, `uio[3]` = SCLK.
