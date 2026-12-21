import cpuPkg::*;

// register file (ID / WB stage)
// R0-R3 x 8 bits, ID reads two operands, WB writes one result, SPI reads back through port 2 when not running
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
    output regType rData2         // operand B for ID, also SPI readback when not running
);

    regType register [0:3];

    // reads --> no clock, a value written this cycle only shows up after the edge
    // (WB --> ID forwarding in the datapath covers that case, so no write-through here)
    // PHYSICAL DESIGN: one-hot decode on read port A cuts the fanout on id_rA[1] (max-slew fix)
    // port A --> decode rAddr1 once into 4 one-hot selects, then AND-OR the words
    // each address bit only drives the decoder instead of all 8 bit muxes (slew fix on id_rA)
    logic [3:0] selA;
    assign selA[0] = (rAddr1 == 2'd0);
    assign selA[1] = (rAddr1 == 2'd1);
    assign selA[2] = (rAddr1 == 2'd2);
    assign selA[3] = (rAddr1 == 2'd3);
    assign rData1 = ({8{selA[0]}} & register[0]) | ({8{selA[1]}} & register[1]) |
                    ({8{selA[2]}} & register[2]) | ({8{selA[3]}} & register[3]);
    // Keep the second read port out of a large inferred indexed mux.  Port 2
    // is used both by the CPU operand-B path and by SPI readback, so its
    // address bits otherwise acquire a high fanout across the mux tree.
    logic [3:0] selB;
    assign selB[0] = (rAddr2 == 2'd0);
    assign selB[1] = (rAddr2 == 2'd1);
    assign selB[2] = (rAddr2 == 2'd2);
    assign selB[3] = (rAddr2 == 2'd3);
    assign rData2 = ({8{selB[0]}} & register[0]) | ({8{selB[1]}} & register[1]) |
                    ({8{selB[2]}} & register[2]) | ({8{selB[3]}} & register[3]);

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
