# Memory and SPI Integration Verification

## Overview

The two self-checking SystemVerilog testbenches in this directory verify
`regFile.sv` and `memFile.sv` independently and in an integration harness
with the actual SPI slave and mode controller.

The harness drives the datapath's store, load and write-back controls
directly. It does not execute instructions or instantiate the pipelined
datapath.
The write-port mux and write restrictions are modeled from the team design
document; the final datapath must implement and independently verify
that same behavior.

## Running the Tests

Run these commands from the repository root. Icarus Verilog is required
(`sudo apt install -y iverilog` on Ubuntu/WSL).

### Standalone Memory/Register File Test

```sh
mkdir -p /tmp/ieee-memory-test
iverilog -g2012 -s tb_memory_files \
  -o /tmp/ieee-memory-test/memory_test.vvp \
  src/cpu/cpuPkg.sv \
  src/cpu/regFile.sv \
  src/cpu/memFile.sv \
  src/spi_verification/tb_memory_files.sv
(cd /tmp/ieee-memory-test && vvp memory_test.vvp)
```

### SPI/Memory Integration Harness Test

```sh
iverilog -g2012 -s tb_spi_memory_integration \
  -o /tmp/ieee-memory-test/spi_integration.vvp \
  src/cpu/cpuPkg.sv \
  src/cpu/regFile.sv \
  src/cpu/memFile.sv \
  src/cpu/mode_ctrl.sv \
  src/spi_slave/spi_synchronizer.sv \
  src/spi_slave/spi_shift.sv \
  src/spi_slave/spi_slave.sv \
  src/spi_verification/tb_spi_memory_integration.sv
(cd /tmp/ieee-memory-test && vvp spi_integration.vvp)
```

Both tests generate VCD waveforms in the temporary simulation directory.
Open either waveform with GTKWave if further debugging is needed.

```sh
gtkwave /tmp/ieee-memory-test/memory_files.vcd
gtkwave /tmp/ieee-memory-test/spi_memory_integration.vcd
```

## Standalone Test Coverage

The testbench maintains independent expected values for every register and
DMEM location and compares all five read outputs before and after the
system clock's rising edge.

- Asynchronous active-low reset and reset priority over writes.
- Writes to all four registers (including R0) and all four DMEM locations.
- All combinations of the two register operand read addresses and the
  independent readback address.
- Independent DMEM load/readback addresses and write-disable behavior.
- Register read timing before and after writeback.
- Same-address DMEM read/write: the load read and the readback both return
  the old value before the edge and the new value after it (both reads are
  combinational; the 3-stage pipeline loads in EX).
- Concurrent accesses to different addresses and a store followed by a load.
- All 256 possible 8-bit data values in both modules, distributed across
  their four addresses.
- Reset after the storage arrays have been populated.

## Integration Harness Test Coverage

The actual SPI slave, mode controller, register file and DMEM are
instantiated together at a 50 MHz system clock and 6.25 MHz SPI clock.

- Zeroed storage and LOAD mode after reset.
- SPI preloading of DMEM and actual serial readback over MISO.
- Address aliasing and back-to-back transfers within one CS_n frame.
- Incomplete DMEM writes and reserved register write commands.
- START acceptance from LOAD/DONE and rejection of START during RUN.
- Write restrictions modeled in the harness: CPU writes only in RUN and
  SPI DMEM writes only while the CPU is stopped.
- Manually driven CPU store, load and writeback operations,
  with results read back through the SPI slave.
- DONE status, memory updates after completion and storage retention
  across restart.
- Reset while RUN is active.

## Simulation Results

Both testbenches passed using Icarus Verilog against the 3-stage pipeline
RTL with the combinational DMEM read (December 19, 2026). They were first
written for the 4-stage RTL (commit `e8bad97`, December 18, 2026), where the
DMEM load read was registered.

```text
PASS: all standalone memory/register checks (585 cycles)
PASS: all SPI/memory integration harness checks completed
```

The integration waveform was inspected in GTKWave from approximately
84.95 to 90.35 microseconds. In this interval, the master attempts to
write 0xFF to DMEM[0] during RUN. The raw SPI DMEM write pulse is visible,
but the harness keeps the gated write enable low. The readback value
remains 0x96, confirming that the attempted write did not reach DMEM.

## Remaining Work

The final CPU datapath and TinyTapeout top-level still need system-level
verification. In particular, the actual instruction fetch/retirement
sequence, forwarding, branch flushes, program completion, PC and
flag status bits, and SPI write restrictions in the real integration
must be tested. The integration harness holds the PC and flag status bits
at zero and manually supplies the end-of-program and CPU-side control
signals, so these tests should not be treated as full CPU verification.

## Automated Regression

To compile and run all three verification testbenches from the repository root:

```sh
bash src/spi_verification/run_verification.sh
```

The script saves simulation logs and VCD waveforms in a temporary directory
and stops if any test fails. All three testbenches passed during validation
of the regression runner.
