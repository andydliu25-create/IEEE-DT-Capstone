# End-to-End SPI Verification Test Plan

## Objective

Verify that the SPI master can load instructions and data into the
actual CPU, start program execution, and retrieve the correct results
through MISO without directly modifying internal CPU registers.

These tests extend the existing standalone SPI and memory verification
to cover the complete pipelined CPU.

## SPI Transactions

Each transaction consists of a command byte followed by a data byte.
Chip select remains low across both bytes.

| Command | Operation |
|---|---|
| 0x80-0x83 | Write IMEM slots 0-3 |
| 0x90-0x93 | Write DMEM locations 0-3 |
| 0xB0, data 0x01 | Start execution |
| 0x10-0x13 | Read DMEM locations 0-3 |
| 0x20-0x23 | Read registers R0-R3 |
| 0x30 | Read CPU status |

Read transactions use 0x00 as the second byte. The returned data is
sampled from MISO during that byte.

## Initial Test Conditions

Reset the CPU before each independent test so that the registers
and data memory begin at zero.

Load all four instructions through SPI, preload DMEM if required,
and send the START command. Poll the status byte with a bounded
timeout before checking the execution results.

START is not equivalent to reset. START preserves the registers
and DMEM while restarting execution.

## Directed Program Tests

All instruction bytes and expected data values below are hexadecimal.
Register values are listed in R0, R1, R2, R3 order.

| Test | IMEM Program | Expected Registers |
|---|---|---|
| NOP | 83 83 83 83 | 00 00 00 00 |
| Arithmetic forwarding | 93 91 14 15 | 04 08 00 00 |
| Logical operations | 93 96 51 44 | 01 03 00 00 |
| Load-use and store | E4 95 9A F6 | 00 A6 02 00 |
| Taken branch | 00 61 9F 99 | 00 00 01 00 |
| Signed comparison | A1 01 61 95 | FF 01 00 00 |

### Test 1: NOP and Program Completion

Execute four NOP instructions (0x83).

The CPU should reach DONE without changing any registers,
data memory locations, or comparison flags.

### Test 2: Arithmetic Forwarding

- ADDI R0, 3
- ADDI R0, 1
- ADD R1, R0
- ADD R1, R1

Expected R0 = 0x04 and R1 = 0x08.

Consecutive dependent instructions exercise forwarding and
verify that the final instruction completes its writeback.

### Test 3: Logical Operations

- ADDI R0, 3
- ADDI R1, 2
- XOR R0, R1
- OR R1, R0

Expected R0 = 0x01 and R1 = 0x03.

Both logical results can be checked independently through SPI.

### Test 4: Load-Use Hazard and Store

Preload DMEM[0] with 0xA5 through SPI.

- LW R1, R0
- ADDI R1, 1
- ADDI R2, 2
- SW R1, R2

Expected R1 = 0xA6 and R2 = 0x02.
Expected DMEM[0] = 0xA5 and DMEM[2] = 0xA6.

The instruction immediately following LW depends on the loaded
value, exercising load-use hazard handling. The subsequent store
also depends on a recently generated address.

### Test 5: Taken Branch

- CMP R0, R0
- JE +1
- ADDI R3, 3
- ADDI R2, 1

The jump should skip slot 2 and continue at slot 3.

Expected R2 = 0x01, R3 = 0x00, EQ = 1, and LT = 0.

This checks comparison flag handling and prevents a wrong-path
instruction from modifying architectural state.

### Test 6: Signed Comparison and Untaken Branch

- SUBI R0, 1
- CMP R0, R1
- JE +1
- ADDI R1, 1

Expected R0 = 0xFF and R1 = 0x01.

The comparison treats 0xFF as signed -1, so LT should be 1
and EQ should be 0. The JE must not be taken.

## Status Checks

The status byte contains running in bit 0, done in bit 1,
EQ in bit 3, LT in bit 4, and PC in bits 6:5.

Following the current pipeline design, completed programs should
have PC = 3 and running = 0.

Expected final status values:

- Tests 1-4: 0x62
- Test 5: 0x6A
- Test 6: 0x72

The testbench should allow enough time for the pipeline to retire
the final instruction. A short program may finish before the first
SPI status read, so observing RUN through SPI is not mandatory.

## Additional Planned Coverage

- Reload and restart without resetting registers or DMEM.
- Verify that START clears flags and previous DONE status.
- Verify that the CPU remains stopped after program completion.
- Check the TinyTapeout pin mapping once the wrapper is available.

## Verification Status

These are planned test cases with calculated expected results.
Actual CPU simulation results are pending completion of the
pipelined datapath and system integration.

