import cpuPkg::*;

// data memory (EX / WB stage)
// 4 words x 8 bits, LW reads it, SW writes it, SPI preloads/reads-back
// rData is registered --> LW sends the address in EX and gets the data in WB
// rData updates every cycle (old skipped write cycles), new readback port for SPI
module memFile (
    input logic clk,
    input logic rst_n,
    input logic wEnable,          // SW in EX, or SPI write when not running (muxed in datapath)
    input regIdxAddr wAddr,       // write address
    input regType wData,          // write data
    input regIdxAddr rAddr,       // LW address in EX --> R[Rm][1:0]
    output regType rData,         // registered --> data for the LW now in WB
    input regIdxAddr rbIdx,       // SPI readback index
    output regType rbData         // combinational --> memory[rbIdx] for SPI readback
);

    regType memory [0:3];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int k = 0; k < 4; k++) begin
                memory[k] <= '0;
            end
            rData <= '0;
        end
        else begin
            if (wEnable) begin
                memory[wAddr] <= wData;
            end
            // read every cycle, no enable --> a same-edge write to rAddr gives the old value
            rData <= memory[rAddr];
        end
    end

    // SPI readback --> no clock, the byte is ready as soon as rbIdx changes
    assign rbData = memory[rbIdx];

endmodule