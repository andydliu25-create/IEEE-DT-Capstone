import cpuPkg::*;

// hazard unit (ID stage) --> decides forwarding, load-use stall and jump flush
// purely combinational, looks at the instruction in ID and the older ones in EX and WB
// priority --> flush > stall, and for forwarding EX > WB (EX holds the newer value)
module hazard_unit (
    // instruction in ID (consumer that may need forwarding/stalling))
    input logic id_valid,
    input regIdxAddr id_rA,       // instr[3:2]
    input regIdxAddr id_rB,       // instr[1:0]
    input logic id_usesA,         // rA is really read as a register
    input logic id_usesB,         // rB is really read as a register

    // instruction in EX (one older than ID)
    input logic ex_valid,
    input regIdxAddr ex_rd,
    input logic ex_regWrite,
    input logic ex_memRead,       // LW --> its data only exists in WB
    input logic ex_jumpTaken,     // taken JE / JL in EX (already ANDed with ex_valid and the flag)

    // instruction in WB (two older than ID)
    input logic wb_valid,
    input regIdxAddr wb_rd,
    input logic wb_regWrite,

    // outputs for the datapath to decide what to do 
    // includes forwarding routes from EX and WB
    // also includes stall or flush signals
    output logic fwdA_fromEX,     // opA <-- ex ALU result
    output logic fwdA_fromWB,     // opA <-- wb_data
    output logic fwdB_fromEX,     // opB <-- ex ALU result
    output logic fwdB_fromWB,     // opB <-- wb_data
    output logic stall,           // hold PC and IF/ID, send a bubble into EX
    output logic flush            // kill IF/ID and ID/EX (the 2 instrs behind a taken jump)
);

    logic exWrites;               // EX will write a register and the value is already ready
    logic wbWrites;               // WB is writing a register this cycle
    logic exLoad;                 // EX is a LW, value not ready yet
    logic loadUse;

    // checks which stages have a register value ready (exLoad = LW in EX, value not ready yet)
    assign exWrites = ex_valid && ex_regWrite && !ex_memRead;
    assign wbWrites = wb_valid && wb_regWrite;
    assign exLoad = ex_valid && ex_memRead;

    // forwarding --> take the newest value of a register ID reads
    // EX checked first, WB only if EX doesn't match
    assign fwdA_fromEX = id_usesA && exWrites && (ex_rd == id_rA);
    assign fwdA_fromWB = id_usesA && wbWrites && (wb_rd == id_rA) && !fwdA_fromEX;
    assign fwdB_fromEX = id_usesB && exWrites && (ex_rd == id_rB);
    assign fwdB_fromWB = id_usesB && wbWrites && (wb_rd == id_rB) && !fwdB_fromEX;

    // load-use --> LW in EX and ID reads its Rd, nothing to forward yet so wait 1 cycle
    // next cycle the LW is in WB and the value comes through fwd*_fromWB
    assign loadUse = id_valid && exLoad &&
                     ((id_usesA && (ex_rd == id_rA)) || (id_usesB && (ex_rd == id_rB)));

    // jump taken in EX --> the 2 younger instrs (IF/ID and ID/EX) are wrong path
    assign flush = ex_jumpTaken;

    // flush wins --> no point stalling an instruction that is being killed
    assign stall = loadUse && !flush;

endmodule