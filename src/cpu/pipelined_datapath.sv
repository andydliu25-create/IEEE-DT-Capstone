import cpuPkg::*;

module datapath (
  input logic clk,
  input logic rst_n,

  input logic [1:0] immediate,
  input logic regImm,
  
  input logic [1:0] id_shiftMode,
  input aluOp id_ALUsel,
  input logic id_valid,
  input logic id_regWrite,
  input regIdxAddr id_regDest,

  input logic fwdA_fromEX,
  input logic fwdA_fromWB,
  input logic fwdB_fromEX,
  input logic fwdB_fromWB,
  
  input regIdxAddr regReadAddr1,
  input regIdxAddr regReadAddr2,

  input regIdxAddr rbIdx,
  output regType rbData
);

  regType id_opA, id_opB, forward_opA, forward_opB;

  always_comb begin
    if (fwdA_fromEX)
      forward_opA = ex_ALUOut;
    else if (fwdA_fromWB)
      forward_opA = wb_result;
    else
      forward_opA = id_opA;

    if (fwdB_fromEX)
      forward_opB = ex_ALUOut;
    else if (fwdB_fromWB)
      forward_opB = wb_result;
    else
      forward_opB = id_opB;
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
    .wEnable(wb_valid && wb_regWrite),
    .wAddr(wb_regDest),
    .wData(wb_result),
    .rAddr1(regReadAddr1),
    .rAddr2(regReadAddr2),
    .rData1(id_opA),
    .rData2(id_opB),
    .rbIdx(rbIdx),
    .rbData(rbData)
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
      wb_valid <= 1'b0;
      wb_regWrite <= 1'b0;
      wb_result <= 8'h00;
      wb_regDest <= 2'b00;
    end
    
    else begin
      ex_opA <= forward_opA;
      ex_opB <= regImm ? {6'b0, immediate} : forward_opB;
      ex_ALUsel <= id_ALUsel;
      ex_regDest <= id_regDest;
      ex_valid <= id_valid;
      ex_regWrite <= id_regWrite;
      ex_shiftMode <= id_shiftMode;

      wb_result <= ex_ALUOut;
      wb_valid <= ex_valid;
      wb_regDest <= ex_regDest;
      wb_regWrite <= ex_regWrite;
    end
  end

  alu alunit (
    .src1(ex_opA),
    .src2(ex_opB),
    .sel(ex_ALUsel),
    .mode(ex_shiftMode),
    .result(ex_ALUOut)
  );
  
endmodule
