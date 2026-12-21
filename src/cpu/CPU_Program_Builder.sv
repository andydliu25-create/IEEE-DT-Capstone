

import cpuPkg::*;
import instruction_encoder::*;

class CPU_Program_Builder;
  
  logic [7:0] Program [0:3];
  int num_words;

  function new();
    clear();
  endfunction

  function void clear();
    for(int i = 0; i < 4; i++) this.Program[i] = 8'h83;
    this.num_words = 0;
  endfunction

  function void addInstruction(logic [7:0] instruction);
    if(this.num_words < 4) begin
       this.Program[this.num_words] = instruction;
       this.num_words++;
    end
    else $fatal(1, "Insufficient space - Instruction File cannot add another instruction.");
  endfunction

  function void buildArithmeticTest();
    clear();
    addInstruction(encode_i(2'b01, 3, ADDI));
    addInstruction(encode_r(2'b01, 2'b01, ADD));
    addInstruction(encode_i(2'b01, 2, SUBI));
  endfunction


  function void buildLogicalImmediateTest();
    clear();
    addInstruction(encode_i(2'b01, 2'd3, ORI));
    addInstruction(encode_i(2'b01, 2'd1, XORI));
    addInstruction(encode_i(2'b01, 2'd1, ANDI));
  endfunction


  function void buildLogicalRegisterTest();
    clear();
    addInstruction(encode_i(2'b00, 2'd3, ADDI));
    addInstruction(encode_r(2'b00, 2'b01, OR));
    addInstruction(encode_r(2'b01, 2'b00, XOR));
    addInstruction(encode_r(2'b00, 2'b01, AND));
endfunction


  function void buildArithmeticBoundaryTest();
    clear();
    addInstruction(encode_i(2'b01, 1, SUBI));
    addInstruction(encode_i(2'b01, 1, ADDI));
    addInstruction(encode_i(2'b10, 2, ADDI));
    addInstruction(encode_r(2'b10, 2'b01, SUB));
  endfunction


  function void buildShiftTest();
    clear();
    addInstruction(encode_i(2'b01, 2, SUBI));
    addInstruction(encode_shift(2'b01, 2'b00));
    addInstruction(encode_shift(2'b01, 2'b10));
    addInstruction(encode_shift(2'b01, 2'b01));
  endfunction

  function void buildLoadStoreTest();
    clear();
    addInstruction(encode_i(2'b01, 2'd3, ADDI));
    addInstruction(encode_mem(2'b01, 2'b00, SW));
    addInstruction(encode_mem(2'b10, 2'b00, LW));
    addInstruction(encode_r(2'b10, 2'b10, ADD));
  endfunction


  function void buildJETakenTest();
    clear();
    addInstruction(encode_r(2'b01, 2'b00, CMP));
    addInstruction(encode_branch(4'b0001, JE));
    addInstruction(encode_i(2'b10, 2'd2, ADDI));
    addInstruction(encode_i(2'b10, 2'd1, ADDI));
  endfunction


  function void buildJENotTakenTest();
    clear();
    addInstruction(encode_i(2'b01, 2'd2, ADDI));
    addInstruction(encode_r(2'b01, 2'b00, CMP));
    addInstruction(encode_branch(4'b0001, JE));
    addInstruction(encode_i(2'b10, 2'd2, ADDI));
  endfunction


  function void buildSignedBranchTest();
    clear();
    addInstruction(encode_i(2'b01, 2'd1, SUBI));
    addInstruction(encode_r(2'b00, 2'b01, CMP));
    addInstruction(encode_branch(4'b0000, JL));
    addInstruction(encode_i(2'b10, 2'd1, ADDI));
  endfunction



  function void buildLoopTest();
    clear();
    addInstruction(encode_i(2'b10, 2'd3, ADDI));
    addInstruction(encode_i(2'b01, 2'd1, ADDI));
    addInstruction(encode_r(2'b10, 2'b01, CMP));
    addInstruction(encode_branch(4'b1101, JL));
  endfunction



  function void buildNOPTest();
    clear();
    addInstruction(encode_i(2'b01, 2, ADDI));
    addInstruction(8'h83);
    addInstruction(encode_i(2'b01, 3, ADDI));
    addInstruction(encode_i(2'b10, 1, ADDI));
  endfunction



  function void buildNaturalCompletionTest();
    clear();
    addInstruction(encode_i(2'b01, 2, ADDI));
    addInstruction(encode_r(2'b01, 2'b01, ADD));
  endfunction

endclass


















