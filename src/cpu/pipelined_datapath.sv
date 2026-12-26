import cpuPkg::*;

// 3-stage pipeline: IF | ID | EX (+ write back at the end of EX)
module pipelined_datapath (
  input logic clk,
  input logic rst_n,

  input logic running,
  input logic clear,            // START --> clears PC, flags, valid bits

  input logic imem_we,          // SPI write to IMEM
  input logic dmem_we,          // SPI write to DMEM
  input regIdxAddr spi_wAddr,
  input regType spi_wData,

  input regIdxAddr rbIdx,       // register / DMEM index for SPI readback
  output regType reg_rbData,
  output regType dmem_rbData,

  output pcType pc,             // slot being fetched
  output logic eq,              // stored flags
  output logic lt,
  output logic end_of_program
);

  // IF and ID
  logic fetchValid;             // 0 once slot 3 has been fetched
  instruction id_instr;         // instructFile rData = IF/ID instruction
  pcType id_pc;                 // PC of the instruction in ID
  logic id_valid;

  logic [1:0] immediate;
  logic regImm;                 // 1 = immediate, 0 = register
  logic [1:0] id_shiftMode;
  aluOp id_ALUsel;

  regIdxAddr regReadAddr1, regReadAddr2;
  regIdxAddr id_regDest;

  logic id_regWrite;
  logic id_memRead, id_memWrite;
  logic id_flagWrite;
  logic id_isJE, id_isJL;
  logic id_usesA, id_usesB;     // rA / rB is really read as a register

  regType id_opA, id_opB;       // regFile outputs before forwarding
  regType forward_opA, forward_opB;

  // hazard unit
  logic fwdA, fwdB;             // take the EX result instead of regFile
  logic flush;                  // kill the 2 instrs behind a taken jump

  // EX
  regType ex_opA;               // ALU operand A, also SW data
  regType ex_opB;               // ALU operand B, also LW/SW address
  aluOp ex_ALUsel;
  logic [1:0] ex_shiftMode;
  regIdxAddr ex_regDest;

  logic ex_valid, ex_regWrite;
  logic ex_memRead, ex_memWrite;
  logic ex_flagWrite;
  logic ex_isJE, ex_isJL;

  pcType ex_pc;                 // PC of the instruction in EX
  logic [1:0] ex_offset;        // low 2 bits of the jump offset

  regType ex_ALUOut;
  regType ex_memData;           // LW data
  regType ex_result;            // value written to Rd and forwarded to ID
  logic alu_eq, alu_lt;         // flags before they are stored
  logic ex_jumpTaken;
  pcType ex_jumpTarget;

  logic dmem_wEnable;           // DMEM write port, shared by SW and SPI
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

  // registered output is the IF/ID instruction register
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

  // rA is both a source and Rd
  assign id_regDest = regReadAddr1;

  regFile register_file (
    .clk(clk),
    .rst_n(rst_n),
    // PHYSICAL DESIGN: no running gate, ex_valid is only 1 while running (cuts fanout on running)
    .wEnable(ex_valid && ex_regWrite),   // written back at the end of EX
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

  // EX is the only older stage, so it is the only one to forward from
  assign forward_opA = fwdA ? ex_result : id_opA;
  assign forward_opB = fwdB ? ex_result : id_opB;

  // PC moves along with its instruction
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
      id_pc <= '0;
    else if (clear)
      id_pc <= '0;
    else if (running)
      id_pc <= pc;
  end

  // only used by a valid jump, so no async reset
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

  // ignored when ex_valid = 0, so no reset or enable
  always_ff @(posedge clk) begin
    ex_opA <= forward_opA;
    ex_opB <= regImm ? {6'b0, immediate} : forward_opB;
    ex_offset <= id_instr[1:0];
  end

  // also ignored when ex_valid = 0, so clear does not need to reset these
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
    // PHYSICAL DESIGN: no running gate, ex_valid is only 1 while running (cuts fanout on running)
    else if (ex_valid && ex_flagWrite) begin
      eq <= alu_eq;
      lt <= alu_lt;
    end
  end

  // PHYSICAL DESIGN: no running gate, ex_valid is only 1 while running (cuts fanout on running)
  assign ex_jumpTaken = ex_valid && ((ex_isJE && eq) || (ex_isJL && lt));

  // PC + 1 + offset, wraps to 2 bits so only the low 2 offset bits matter
  assign ex_jumpTarget = ex_pc + 2'd1 + ex_offset[1:0];

  // DMEM write port --> SW while running, SPI otherwise
  // PHYSICAL DESIGN: address and data muxes select on cpu_memWrite instead of running (cuts fanout on running)
  logic cpu_memWrite;
  assign cpu_memWrite = ex_valid && ex_memWrite;

  assign dmem_wEnable = (!running && dmem_we) || cpu_memWrite;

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

  // LW takes the DMEM data, everything else takes the ALU result
  assign ex_result = ex_memRead ? ex_memData : ex_ALUOut;

  // SPI readback shares the CPU read ports --> only valid when not running
  assign reg_rbData = id_opB;
  assign dmem_rbData = ex_memData;

  // program is done once fetch stopped and the pipeline is empty
  assign end_of_program = running && !fetchValid &&
                         !id_valid && !ex_valid;

endmodule
