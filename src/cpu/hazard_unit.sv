import cpuPkg::*;

// hazard unit (ID stage) --> forwarding and jump flush for the 3-stage pipeline
// purely combinational, compares the instruction in ID with the one in EX
// no load-use stall --> LW data is ready in EX, so EX -> ID forwarding covers it
module hazard_unit (
    // instruction in ID (consumer)
    input regIdxAddr id_rA,       // instr[3:2]
    input regIdxAddr id_rB,       // instr[1:0]
    input logic id_usesA,         // rA is really read as a register
    input logic id_usesB,         // rB is really read as a register

    // instruction in EX (one older than ID, writes back at the end of EX)
    input logic ex_valid,
    input regIdxAddr ex_rd,
    input logic ex_regWrite,
    input logic ex_jumpTaken,     // taken JE / JL in EX

    output logic fwdA,            // opA <-- EX result
    output logic fwdB,            // opB <-- EX result
    output logic flush            // kill IF/ID and ID/EX (the 2 instrs behind a taken jump)
);

    // EX will write a register this cycle that ID is reading --> take the EX result
    assign fwdA = id_usesA && ex_valid && ex_regWrite && (ex_rd == id_rA);
    assign fwdB = id_usesB && ex_valid && ex_regWrite && (ex_rd == id_rB);

    // jump taken in EX --> the 2 younger instrs are wrong path
    assign flush = ex_jumpTaken;

endmodule
