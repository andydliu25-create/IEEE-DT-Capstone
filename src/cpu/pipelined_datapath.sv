import cpuPkg::*;

module pipelined_datapath (
  input logic clk,
  input logic rst_n,

  // NEW mode_ctrl signals 
  input logic running,                        
  input logic clear,           // START pulse --> resets PC, flags, valid bits

  // NEW spi_slave signals
  input logic imem_we,        // SPI write to instructFile
  input logic dmem_we,        // SPI write to memFile
  input regIdxAddr spi_wAddr,                 
  input regType spi_wData,       

  // SPI readback signals
  input regIdxAddr rbIdx,
  output regType reg_rbData,     // renamed from rbData (there are two readback ports now)
  output regType dmem_rbData,    // for DMEM[rbIdx]

  // status signals for cpuTop
  output pcType pc,                           
  output logic eq,                            
  output logic lt,                           
  output logic end_of_program   // for mode_ctrl RUN -> DONE
);

  // changed these from ports to internal signals
  // cpuTop has no decoder / hazard unit / instruction memory to drive them
  // they get driven by instances inside this file instead (because datapath now pipelined)
  // each part of the pipeline is its own module, to be instantiated and all connected here

  logic [1:0] immediate;
  assign immediate = id_instr[1:0];
  logic regImm;                               // decoder useImm (1 = immediate)

  logic [1:0] id_shiftMode;                   // instr[1:0]
  aluOp id_ALUsel;                            // decoder aluSel
  logic id_valid;                             // IF/ID valid register
  logic id_regWrite;                          // decoder regWrite
  regIdxAddr id_regDest;                      // decoder rA

  // hazard unit signals
  logic fwdA_fromEX;                          
  logic fwdA_fromWB;                       
  logic fwdB_fromEX;                          
  logic fwdB_fromWB;                          

  regIdxAddr regReadAddr1;                    // decoder rA
  regIdxAddr regReadAddr2;                    // decoder rB

  // NEW IF stage signals
  logic fetchValid;                           // program_counter -> 0 once slot 3 is fetched
  instruction id_instr;                       // instructFile rData = IF/ID instruction
  pcType id_pc;                               // IF/ID register: PC of the instruction in ID

  // NEW ID stage signals
  // decoder outputs for the instruction in ID, plus the hazard unit's stall/flush
  // that hold the front of the pipeline (load-use) or kill wrong-path instructions (taken jump)
  logic id_memRead;
  logic id_memWrite;
  logic id_flagWrite;
  logic id_isJE, id_isJL;
  logic id_usesA, id_usesB;
  logic stall;
  logic flush;

  // NEW EX stage signals
  // ID/EX register fields for LW/SW, CMP and jumps, then what EX computes from them:
  // ALU compare -> eq/lt flags, jump taken + target -> PC and flush
  pcType ex_pc;
  logic [3:0] ex_offset;
  logic ex_memRead;
  logic ex_memWrite;
  logic ex_flagWrite;
  logic ex_isJE, ex_isJL;
  logic alu_eq, alu_lt;
  logic ex_jumpTaken;
  pcType ex_jumpTarget;

  // memFile write port: SPI owns it while stopped, SW (DMEM[Rm] <- Rs) while running
  logic dmem_wEnable;
  regIdxAddr dmem_wAddr;
  regType dmem_wData;

  // NEW WB stage signals
  // EX/WB register fields plus LW data from memFile; wb_data picks LW data or the ALU result
  // for the register write and WB forwarding, and wb_pc / wb_jumpTaken decide end_of_program
  pcType wb_pc;
  logic wb_memRead;
  logic wb_jumpTaken;
  regType wb_memData;
  regType wb_data;

  regType id_opA, id_opB, forward_opA, forward_opB;
  assign id_shiftMode = id_instr[1:0];
  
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
  
  memFile memory_file (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(dmem_wEnable),          // SW in EX, or SPI write when not running (muxed in datapath)
    .wAddr(dmem_wAddr),       // write address
    .wData(dmem_wData),          // write data
    .rAddr(ex_opB[1:0]),       // LW address in EX --> R[Rm][1:0]
    .rData(wb_memData),
    .rbIdx(rbIdx),
    .rbData(dmem_rbData)
  );

  assign dmem_wEnable = (!running && dmem_we) || (ex_memWrite && running && ex_valid);
  
  assign dmem_wAddr = running ? ex_opB[1:0] : spi_wAddr;
  assign dmem_wData = running ? ex_opA : spi_wData;
  
  instructFile instruction_memory (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(imem_we && !running),
    .wAddr(spi_wAddr),       // SPI slot index, wr_addr[1:0]
    .wData(spi_wData),      // instruction from SPI
    .rEnable(running && !stall && fetchValid),         // 1 --> load rData this cycle, 0 --> hold (stall / not running)
    .rAddr(pc),           // PC --> slot being fetched
    .rData(id_instr)      // fetched instruction for ID
  );

  instruction_decoder instruction_decoder (
    .instr(id_instr),
    .rA(regReadAddr1),         // instr[3:2] = Rd / Ra / Rs
    .rB(regReadAddr2),         // instr[1:0] = Rs / Rb / Rm (or imm, mode, offset bits)
    .aluSel(id_ALUsel),          // old --> aluOperation; ALU operation for EX
    .useImm(regImm),          // 1 = use immediate value, 0 = use register value in EX
    .regWrite(id_regWrite),        // old --> datapath reg_write_enable; writes Rd in WB
    .memRead(id_memRead),         // old --> datapath selRegInput, inverted; 1 = LW, Rd gets DMEM data in WB
    .memWrite(id_memWrite),        // old --> datapath mem_write_enable; SW writes DMEM in EX
    .flagWrite(id_flagWrite),       // old --> datapath flag_write_enable; CMP writes EQ and LT in EX
    .isJE(id_isJE),            // new --> jump if EQ, resolved in EX (offset = instr[3:0], old jumpTarget)
    .isJL(id_isJL),            // new --> jump if LT, resolved in EX
    .usesA(id_usesA),           // new --> instr[3:2] is read as a register (hazard checks)
    .usesB(id_usesB)            // new --> instr[1:0] is read as a register (hazard checks)
  );

  hazard_unit hazard_unit (
    // instruction in ID (consumer that may need forwarding/stalling))
    .id_valid(id_valid),
    .id_rA(regReadAddr1),       // instr[3:2]
    .id_rB(regReadAddr2),       // instr[1:0]
    .id_usesA(id_usesA),         // rA is really read as a register
    .id_usesB(id_usesB),         // rB is really read as a register
    .ex_valid(ex_valid),
    .ex_rd(ex_regDest),
    .ex_regWrite(ex_regWrite),
    .ex_memRead(ex_memRead),       // LW --> its data only exists in WB
    .ex_jumpTaken(ex_jumpTaken),     // taken JE / JL in EX (already ANDed with ex_valid and the flag)

    .wb_valid(wb_valid),
    .wb_rd(wb_regDest),
    .wb_regWrite(wb_regWrite),

    // outputs for the datapath to decide what to do 
    // includes forwarding routes from EX and WB
    // also includes stall or flush signals
    .fwdA_fromEX(fwdA_fromEX),     // opA <-- ex ALU result
    .fwdA_fromWB(fwdA_fromWB),     // opA <-- wb_data
    .fwdB_fromEX(fwdB_fromEX),     // opB <-- ex ALU result
    .fwdB_fromWB(fwdB_fromWB),     // opB <-- wb_data
    .stall(stall),           // hold PC and IF/ID, send a bubble into EX
    .flush(flush)            // kill IF/ID and ID/EX (the 2 instrs behind a taken jump)
  );

  assign wb_data = wb_memRead ? wb_memData : wb_result;
  assign id_regDest = regReadAddr1;
    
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
  
  regType ex_ALUOut;
  regType ex_opA, ex_opB;
  aluOp ex_ALUsel;
  logic ex_valid, ex_regWrite;
  logic [1:0] ex_shiftMode;
  regIdxAddr ex_regDest;

  logic wb_valid, wb_regWrite;
  regIdxAddr wb_regDest;
  regType wb_result;

  regFile register_file (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(running && wb_valid && wb_regWrite),  
    .wAddr(wb_regDest),
    .wData(wb_data),                          // CHANGED --> was wb_result
    .rAddr1(regReadAddr1),
    .rAddr2(regReadAddr2),
    .rData1(id_opA),
    .rData2(id_opB),
    .rbIdx(rbIdx),
    .rbData(reg_rbData)                       // CHANGED --> .rbData(rbData)
  );

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ex_valid <= 1'b0;
      ex_regWrite <= 1'b0;
      ex_opA <= 8'h00;
      ex_opB <= 8'h00;
      ex_ALUsel <= ADDS;
      ex_regDest <= 2'b00;
      ex_shiftMode <= 2'b00;
      ex_memRead <= 1'b0;
      ex_memWrite <= 1'b0;
      ex_flagWrite <= 1'b0;
      ex_isJE <= 1'b0;
      ex_isJL <= 1'b0;
      ex_offset <= '0;
      
      wb_valid <= 1'b0;
      wb_regWrite <= 1'b0;
      wb_result <= 8'h00;
      wb_regDest <= 2'b00;
      wb_memRead <= 1'b0;
    end
    
    else begin
      ex_opA <= forward_opA;
      ex_opB <= regImm ? {6'b0, immediate} : forward_opB;
      ex_ALUsel <= id_ALUsel;
      ex_regDest <= id_regDest;
      ex_valid <= id_valid;
      ex_regWrite <= id_regWrite;
      ex_shiftMode <= id_shiftMode;
      ex_memRead <= id_memRead;
      ex_memWrite <= id_memWrite;
      ex_flagWrite <= id_flagWrite;
      ex_isJE <= id_isJE;
      ex_isJL <= id_isJL;
      ex_offset <= id_instr[3:0];

      wb_result <= ex_ALUOut;
      wb_valid <= ex_valid;
      wb_regDest <= ex_regDest;
      wb_regWrite <= ex_regWrite;
      wb_memRead <= ex_memRead;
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

  // TO DO (finishing module / processor so everything connects and pipeline works with features intended)
  // - instantiate PC, instruction memory, decoder, hazard unit, data memory (they drive the signals above)
  // - IF/ID register: carry the PC and a valid bit along with the fetched instruction
  // - pipeline registers: only update while running, reset valid bits on START, bubble on stall, kill on flush
  // - pass LW/SW, CMP and jump control bits from ID through EX to WB
  // - EX: save eq/lt on CMP, take jumps (PC + 1 + offset), write data memory on SW
  // - WB: write LW data or the ALU result to the register (and forward it); signal end_of_program after slot 3

endmodule
