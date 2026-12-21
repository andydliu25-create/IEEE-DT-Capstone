import cpuPkg::*;

// 3-stage pipeline: IF | ID | EX (+ write back at the end of EX)
module pipelined_datapath (
  input logic clk,
  input logic rst_n,

  input logic running,
  input logic clear,           // START clears execution state, keeping program/data

  input logic imem_we,         // SPI instruction-memory write request
  input logic dmem_we,         // SPI data-memory write request
  input regIdxAddr spi_wAddr,
  input regType spi_wData,

  input regIdxAddr rbIdx,      // Register/memory index selected for SPI readback
  output regType reg_rbData,
  output regType dmem_rbData,

  output pcType pc,            // Current fetch address
  output logic eq,             // Stored comparison flags
  output logic lt,
  output logic end_of_program
);

  // Fetch and Decode
  logic fetchValid;           // Goes low after the last sequential fetch
  instruction id_instr;       // Instruction memory's registered output
  pcType id_pc;               // Address belonging to id_instr
  logic id_valid;

  logic [1:0] immediate;
  logic regImm;               // 1 selects the immediate
  logic [1:0] id_shiftMode;
  aluOp id_ALUsel;

  regIdxAddr regReadAddr1, regReadAddr2;
  regIdxAddr id_regDest;

  logic id_regWrite;          // Write intent, carried forward to EX
  logic id_memRead, id_memWrite;
  logic id_flagWrite;
  logic id_isJE, id_isJL;
  logic id_usesA, id_usesB;   // Whether each instruction field names a read register

  regType id_opA, id_opB;     // Raw register-file outputs
  regType forward_opA, forward_opB;

  // Hazard controls
  logic fwdA, fwdB;          // Take the EX result instead of the register file
  logic flush;               // Discard younger instructions after a taken branch

  // Execute
  regType ex_opA;            // First ALU operand; also SW's data
  regType ex_opB;            // Second ALU operand; also LW/SW's address
  aluOp ex_ALUsel;
  logic [1:0] ex_shiftMode;
  regIdxAddr ex_regDest;

  logic ex_valid, ex_regWrite;
  logic ex_memRead, ex_memWrite;
  logic ex_flagWrite;
  logic ex_isJE, ex_isJL;

  pcType ex_pc;              // Saved instruction address, not the current fetch PC
  logic [1:0] ex_offset;     // Low branch-offset bits; PC target wraps modulo 4

  regType ex_ALUOut;
  regType ex_memData;        // Memory's combinational read output (LW)
  regType ex_result;         // Final value for register writing and forwarding
  logic alu_eq, alu_lt;      // Combinational results before flag storage
  logic ex_jumpTaken;
  pcType ex_jumpTarget;

  logic dmem_wEnable;        // Shared memory write port after CPU/SPI selection
  regIdxAddr dmem_wAddr;
  regType dmem_wData;

  program_counter program_counter (
    .clk(clk),
    .rst_n(rst_n),
    .clear(clear),
    .running(running),
    .stall(1'b0),              // no load-use stall in the 3-stage pipeline
    .jumpTaken(ex_jumpTaken),
    .jumpTarget(ex_jumpTarget),
    .pc(pc),
    .fetchValid(fetchValid)
  );

  // The memory's registered output acts as the IF/ID instruction register.
  instructFile instruction_memory (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(imem_we && !running),
    .wAddr(spi_wAddr),
    .wData(spi_wData),
    .rEnable(running && fetchValid),
    .rAddr(pc),
    .rData(id_instr)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      id_valid <= 1'b0;
    else if (clear)
      id_valid <= 1'b0;
    else if (running) begin
      if (flush)
        id_valid <= 1'b0;
      else
        id_valid <= fetchValid;
    end
  end

  instruction_decoder instruction_decoder (
    .instr(id_instr),
    .rA(regReadAddr1),
    .rB(regReadAddr2),
    .aluSel(id_ALUsel),
    .useImm(regImm),
    .regWrite(id_regWrite),
    .memRead(id_memRead),
    .memWrite(id_memWrite),
    .flagWrite(id_flagWrite),
    .isJE(id_isJE),
    .isJL(id_isJL),
    .usesA(id_usesA),
    .usesB(id_usesB)
  );

  assign immediate = id_instr[1:0];
  assign id_shiftMode = id_instr[1:0];

  // The first register field is both a source and destination.
  assign id_regDest = regReadAddr1;

  regFile register_file (
    .clk(clk),
    .rst_n(rst_n),
    // PHYSICAL DESIGN: dropped running from the write enable to cut fanout on running (max-slew fix)
    .wEnable(ex_valid && ex_regWrite),   // written back at the end of EX (ex_valid is only 1 while running)
    .wAddr(ex_regDest),
    .wData(ex_result),
    .rAddr1(regReadAddr1),
    .rAddr2(running ? regReadAddr2 : rbIdx),   // not running --> SPI readback uses port 2
    .rData1(id_opA),
    .rData2(id_opB)
  );

  hazard_unit hazard_unit (
    .id_rA(regReadAddr1),
    .id_rB(regReadAddr2),
    .id_usesA(id_usesA),
    .id_usesB(id_usesB),

    .ex_valid(ex_valid),
    .ex_rd(ex_regDest),
    .ex_regWrite(ex_regWrite),
    .ex_jumpTaken(ex_jumpTaken),

    .fwdA(fwdA),
    .fwdB(fwdB),
    .flush(flush)
  );

  // EX is the only older stage, its result (ALU or load) is written at the end of this cycle
  assign forward_opA = fwdA ? ex_result : id_opA;
  assign forward_opB = fwdB ? ex_result : id_opB;

  // Carry each instruction's address alongside its data and controls.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      id_pc <= '0;
    else if (clear)
      id_pc <= '0;
    else if (running)
      id_pc <= pc;
  end

  // ex_pc is only observed for a valid branch, so it does not need async reset.
  always_ff @(posedge clk) begin
    if (clear)
      ex_pc <= '0;
    else if (running)
      ex_pc <= id_pc;
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      ex_valid <= 1'b0;
    else if (clear)
      ex_valid <= 1'b0;
    else if (running) begin
      if (flush)
        ex_valid <= 1'b0;
      else
        ex_valid <= id_valid;
    end
  end

  // EX data payload is ignored whenever ex_valid is clear, so it needs no async reset.
  always_ff @(posedge clk) begin
    ex_opA <= forward_opA;
    ex_opB <= regImm ? {6'b0, immediate} : forward_opB;
    ex_offset <= id_instr[1:0];
  end

  // Control state remains reset so invalid payload cannot trigger side effects.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ex_ALUsel <= ADDS;
      ex_shiftMode <= 2'b00;
      ex_regDest <= 2'b00;
      ex_regWrite <= 1'b0;
      ex_memRead <= 1'b0;
      ex_memWrite <= 1'b0;
      ex_flagWrite <= 1'b0;
      ex_isJE <= 1'b0;
      ex_isJL <= 1'b0;
    end
    else begin
      ex_ALUsel <= id_ALUsel;
      ex_shiftMode <= id_shiftMode;
      ex_regDest <= id_regDest;
      ex_regWrite <= id_regWrite;
      ex_memRead <= id_memRead;
      ex_memWrite <= id_memWrite;
      ex_flagWrite <= id_flagWrite;
      ex_isJE <= id_isJE;
      ex_isJL <= id_isJL;
    end
  end
  // Invalid slots may contain old data/control bits. Their valid bits
  // prevent writes and branches, so clear need not reset every field.
  alu alunit (
    .src1(ex_opA),
    .src2(ex_opB),
    .sel(ex_ALUsel),
    .mode(ex_shiftMode),
    .result(ex_ALUOut),
    .eq(alu_eq),
    .lt(alu_lt)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      eq <= 1'b0;
      lt <= 1'b0;
    end
    else if (clear) begin
      eq <= 1'b0;
      lt <= 1'b0;
    end
    // PHYSICAL DESIGN: dropped running from the flag update to cut fanout on running (max-slew fix)
    else if (ex_valid && ex_flagWrite) begin
      eq <= alu_eq;
      lt <= alu_lt;
    end
  end

  // PHYSICAL DESIGN: dropped running from the jump check to cut fanout on running (max-slew fix)
  // ex_valid only holds while running (cleared by START, frozen at 0 after end_of_program)
  // --> no running gate needed here or on the EX writes, which keeps fanout off running
  assign ex_jumpTaken = ex_valid && ((ex_isJE && eq) || (ex_isJL && lt));

  // A branch uses its own saved PC. A 2-bit target wraps modulo 4,
  // so only the low 2 offset bits matter.
  assign ex_jumpTarget = ex_pc + 2'd1 + ex_offset[1:0];

  // CPU owns the memory write port while running; SPI owns it otherwise.
  // PHYSICAL DESIGN: cpu_memWrite selects the DMEM write data instead of running (max-slew fix)
  // cpu_memWrite --> SW in EX, only possible while running, so it can pick the write data too
  // (spreads the 8 data-mux selects off running)
  logic cpu_memWrite;
  assign cpu_memWrite = ex_valid && ex_memWrite;

  assign dmem_wEnable = (!running && dmem_we) || cpu_memWrite;

  // Use the local write transaction as the mux select.  This keeps the
  // address mux off the global running net, just as dmem_wData is above.
  assign dmem_wAddr = cpu_memWrite ? ex_opB[1:0] : spi_wAddr;
  assign dmem_wData = cpu_memWrite ? ex_opA : spi_wData;

  memFile memory_file (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(dmem_wEnable),
    .wAddr(dmem_wAddr),
    .wData(dmem_wData),
    .rAddr(running ? ex_opB[1:0] : rbIdx),     // not running --> SPI readback uses the LW port
    .rData(ex_memData)
  );

  // The memory's combinational read supplies load data during EX.
  // Use this same selected value for both writing and forwarding.
  assign ex_result = ex_memRead ? ex_memData : ex_ALUOut;

  // SPI readback shares the CPU read ports --> only valid when not running
  assign reg_rbData = id_opB;
  assign dmem_rbData = ex_memData;

  // Finish only after fetching stops and the pipeline drains.
  assign end_of_program = running && !fetchValid &&
                         !id_valid && !ex_valid;

endmodule
