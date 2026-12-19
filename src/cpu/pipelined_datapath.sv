import cpuPkg::*;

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

  logic id_regWrite;          // Write intent, carried forward to WB
  logic id_memRead, id_memWrite;
  logic id_flagWrite;
  logic id_isJE, id_isJL;
  logic id_usesA, id_usesB;   // Whether each instruction field names a read register

  regType id_opA, id_opB;     // Raw register-file outputs
  regType forward_opA, forward_opB;

  // Hazard controls
  logic fwdA_fromEX, fwdA_fromWB;
  logic fwdB_fromEX, fwdB_fromWB;
  logic stall;               // Hold Fetch/Decode, insert a bubble into EX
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
  logic [3:0] ex_offset;     // Signed offset bits; interpreted with $signed below

  regType ex_ALUOut;
  logic alu_eq, alu_lt;      // Combinational results before flag storage
  logic ex_jumpTaken;
  pcType ex_jumpTarget;

  logic dmem_wEnable;        // Shared memory write port after CPU/SPI selection
  regIdxAddr dmem_wAddr;
  regType dmem_wData;

  // Writeback
  logic wb_valid, wb_regWrite;
  logic wb_memRead;          // Selects load data; does not start a memory read
  regIdxAddr wb_regDest;
  regType wb_result;         // Saved ALU result
  regType wb_memData;        // Memory's registered read output
  regType wb_data;           // Final value for register writing and forwarding

  pcType wb_pc;             // Retained for tracking; not used by completion logic
  logic wb_jumpTaken;

  program_counter program_counter (
    .clk(clk),
    .rst_n(rst_n),
    .clear(clear),
    .running(running),
    .stall(stall),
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
    .rEnable(running && !stall && fetchValid),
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
      else if (!stall)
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
    .wEnable(running && wb_valid && wb_regWrite),
    .wAddr(wb_regDest),
    .wData(wb_data),
    .rAddr1(regReadAddr1),
    .rAddr2(regReadAddr2),
    .rData1(id_opA),
    .rData2(id_opB),
    .rbIdx(rbIdx),
    .rbData(reg_rbData)
  );

  hazard_unit hazard_unit (
    .id_valid(id_valid),
    .id_rA(regReadAddr1),
    .id_rB(regReadAddr2),
    .id_usesA(id_usesA),
    .id_usesB(id_usesB),

    .ex_valid(ex_valid),
    .ex_rd(ex_regDest),
    .ex_regWrite(ex_regWrite),
    .ex_memRead(ex_memRead),
    .ex_jumpTaken(ex_jumpTaken),

    .wb_valid(wb_valid),
    .wb_rd(wb_regDest),
    .wb_regWrite(wb_regWrite),

    .fwdA_fromEX(fwdA_fromEX),
    .fwdA_fromWB(fwdA_fromWB),
    .fwdB_fromEX(fwdB_fromEX),
    .fwdB_fromWB(fwdB_fromWB),
    .stall(stall),
    .flush(flush)
  );

  // EX holds the newer result, so it has priority over WB.
  always_comb begin
    if (fwdA_fromEX)
      forward_opA = ex_ALUOut;
    else if (fwdA_fromWB)
      forward_opA = wb_data;
    else
      forward_opA = id_opA;

    if (fwdB_fromEX)
      forward_opB = ex_ALUOut;
    else if (fwdB_fromWB)
      forward_opB = wb_data;
    else
      forward_opB = id_opB;
  end

  // Carry each instruction's address alongside its data and controls.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      id_pc <= '0;
      ex_pc <= '0;
      wb_pc <= '0;
    end
    else if (clear) begin
      id_pc <= '0;
      ex_pc <= '0;
      wb_pc <= '0;
    end
    else if (running) begin
      if (!stall)
        id_pc <= pc;

      ex_pc <= id_pc;
      wb_pc <= ex_pc;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ex_valid <= 1'b0;
      wb_valid <= 1'b0;
    end
    else if (clear) begin
      ex_valid <= 1'b0;
      wb_valid <= 1'b0;
    end
    else if (running) begin
      // Older instructions keep advancing while ID waits or is flushed.
      wb_valid <= ex_valid;

      if (stall || flush)
        ex_valid <= 1'b0;
      else
        ex_valid <= id_valid;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ex_opA <= 8'h00;
      ex_opB <= 8'h00;
      ex_ALUsel <= ADDS;
      ex_shiftMode <= 2'b00;
      ex_regDest <= 2'b00;
      ex_regWrite <= 1'b0;
      ex_memRead <= 1'b0;
      ex_memWrite <= 1'b0;
      ex_flagWrite <= 1'b0;
      ex_isJE <= 1'b0;
      ex_isJL <= 1'b0;
      ex_offset <= '0;

      wb_result <= 8'h00;
      wb_regDest <= 2'b00;
      wb_regWrite <= 1'b0;
      wb_memRead <= 1'b0;
      wb_jumpTaken <= 1'b0;
    end
    else if (running) begin
      // ID -> EX
      ex_opA <= forward_opA;
      ex_opB <= regImm ? {6'b0, immediate} : forward_opB;
      ex_ALUsel <= id_ALUsel;
      ex_shiftMode <= id_shiftMode;
      ex_regDest <= id_regDest;
      ex_regWrite <= id_regWrite;
      ex_memRead <= id_memRead;
      ex_memWrite <= id_memWrite;
      ex_flagWrite <= id_flagWrite;
      ex_isJE <= id_isJE;
      ex_isJL <= id_isJL;
      ex_offset <= id_instr[3:0];

      // EX -> WB
      wb_result <= ex_ALUOut;
      wb_regDest <= ex_regDest;
      wb_regWrite <= ex_regWrite;
      wb_memRead <= ex_memRead;
      wb_jumpTaken <= ex_jumpTaken;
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
    else if (running && ex_valid && ex_flagWrite) begin
      eq <= alu_eq;
      lt <= alu_lt;
    end
  end

  assign ex_jumpTaken = running && ex_valid &&
                       ((ex_isJE && eq) || (ex_isJL && lt));

  // A branch uses its own saved PC. A 2-bit target wraps modulo 4.
  assign ex_jumpTarget = ex_pc + 1 + $signed(ex_offset);

  // CPU owns the memory write port while running; SPI owns it otherwise.
  assign dmem_wEnable = (!running && dmem_we) ||
                        (running && ex_valid && ex_memWrite);

  assign dmem_wAddr = running ? ex_opB[1:0] : spi_wAddr;
  assign dmem_wData = running ? ex_opA : spi_wData;

  memFile memory_file (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(dmem_wEnable),
    .wAddr(dmem_wAddr),
    .wData(dmem_wData),
    .rAddr(ex_opB[1:0]),
    .rData(wb_memData),
    .rbIdx(rbIdx),
    .rbData(dmem_rbData)
  );

  // The memory read register supplies load data during WB.
  // Use this same selected value for both writing and forwarding.
  assign wb_data = wb_memRead ? wb_memData : wb_result;

  // Finish only after fetching stops and the pipeline drains.
  assign end_of_program = running && !fetchValid &&
                         !id_valid && !ex_valid && !wb_valid;

endmodule
