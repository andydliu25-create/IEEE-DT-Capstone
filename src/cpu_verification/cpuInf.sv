import cpuPkg::*;

interface cpuInf(input logic clk, input logic reset);
    instruction cpuInstruct;

    // retire port: one retired instruction per cycle when retire_valid is high
    logic retire_valid;
    logic [7:0] currPC, currInstruct, nextPC;
    logic [1:0] rs, rd;
    logic [7:0] rsValue, rdResult;
    logic [1:0] memAddr;
    logic [7:0] memData;
    logic eq, lt;

    clocking cbRetireMon @(posedge clk);
        input retire_valid, currPC, currInstruct, nextPC, rs, rd,
              rsValue, rdResult, memAddr, memData, eq, lt;
    endclocking


    modport DUTmp(input clk, input reset, input cpuInstruct);
    modport retireMon(input reset, clocking cbRetireMon);
endinterface


