import cpuPkg::*;

// register file (ID / WB stage)
// R0-R3 x 8 bits, ID reads two operands, WB writes one result, SPI reads any register back
// instructFile (regIdx1 = rAddr1, outData1 = rData1, writeIdx = wAddr, writeData = wData)
module regFile (
    input logic clk,
    input logic rst_n,
    input logic wEnable,          // WB write, already gated with wb_valid and running in datapath
    input regIdxAddr wAddr,       // Rd
    input regType wData,          // ALU result / LW data
    input regIdxAddr rAddr1,      // instr[3:2]
    output regType rData1,        // operand A for ID
    input regIdxAddr rAddr2,      // instr[1:0]
    output regType rData2,        // operand B for ID
    input regIdxAddr rbIdx,       // SPI readback index
    output regType rbData         // R[rbIdx] for SPI readback
);

    regType register [0:3];

    // reads --> no clock, a value written this cycle only shows up after the edge
    // (WB --> ID forwarding in the datapath covers that case, so no write-through here)
    assign rData1 = register[rAddr1];
    assign rData2 = register[rAddr2];
    assign rbData = register[rbIdx];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int k = 0; k < 4; k++) begin
                register[k] <= '0;
            end
        end
        else if (wEnable) begin
            register[wAddr] <= wData;
        end
    end

endmodule