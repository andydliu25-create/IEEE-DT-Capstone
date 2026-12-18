import cpuPkg::*;

module datapath (
  input logic clk,
  input logic rst_n,

  input logic [1:0] immediate,
  input logic regImm,
  
  input logic [1:0] id_shiftMode,
  input logic [2:0] id_ALUsel,
  input logic id_valid,
  input logic id_regWrite,
  input logic [1:0] id_regDest,

  input logic regWriteEnable,
  input regIdxAddr regWriteAddr,
  input regType regWriteData,
  input regIdxAddr regReadAddr1,
  input regIdxAddr regReadAddr2,

  input regIdxAddr rbIdx,
  output regType rbData
);

  logic [7:0] id_opA, id_opB;
  logic [7:0] ALUOut;

  logic [7:0] ex_opA, ex_opB;
  logic [2:0] ex_ALUsel;
  logic ex_valid, ex_regWrite;
  logic [1:0] ex_shiftMode, ex_regDest;

  regFile register_file (
    .clk(clk),
    .rst_n(rst_n),
    .wEnable(regWriteEnable),
    .wAddr(regWriteAddr),
    .wData(regWriteData),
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
    end
    else begin
      ex_opA <= id_opA;
      ex_opB <= regImm ? {6'b0, immediate} : id_opB;
      ex_ALUsel <= id_ALUsel;
      ex_regDest <= id_regDest;
      ex_valid <= id_valid;
      ex_regWrite <= id_regWrite;
      ex_shiftMode <= id_shiftMode;
    end
  end

  alu alunit (
    .src1(ex_opA),
    .src2(ex_opB),
    .sel(ex_ALUsel),
    .mode(ex_shiftMode),
    .result(ALUOut)
  );
  
endmodule
