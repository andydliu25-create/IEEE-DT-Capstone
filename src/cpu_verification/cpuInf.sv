import cpuPkg::*;

interface cpuInf(input logic clk, input logic reset);

    // CPU control signals
    logic running, clear;

    // Instruction and data memory loading
    logic imem_we, dmem_we;
    logic [2:0] wr_addr;
    logic [7:0] wr_data;

    // CPU readback
    logic [4:0] rb_sel;
    logic [7:0] core_rb_data;

    // CPU outputs
    logic [1:0] pc;
    logic eq, lt, end_of_program;

    // Retirement monitoring signals
    logic retire_valid, memWriteFlag, regWriteFlag;
    logic done, branchTaken, nextPCValid;

    logic [7:0] rsValue, rdResult, memData, currInstruct;
    logic [1:0] rs, rd, memAddr;
    logic [1:0] currPC, nextPC;

    // Retirement monitor clocking block
    clocking cbRetireMon @(posedge clk);

        input #1step retire_valid, reset, currPC, nextPC,
                    rs, rd, rsValue, rdResult, memAddr,
                    memData, eq, lt, currInstruct,
                    memWriteFlag, regWriteFlag, done,
                    branchTaken, nextPCValid;

    endclocking

    // Retirement monitor modport
    modport retireMon(clocking cbRetireMon);

endinterface


