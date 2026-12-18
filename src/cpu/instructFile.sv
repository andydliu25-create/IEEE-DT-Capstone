import cpuPkg::*;

module instructFile(
    input logic clk, wEnable, rst_n,
    input regIdxAddr wAddr,       // SPI slot index, wr_addr[1:0]
    input instruction wData,      // instruction from SPI
    input logic rEnable,          // 1 --> load rData this cycle, 0 --> hold (stall / not running)
    input pcType rAddr,           // PC --> slot being fetched
    output instruction rData      // fetched instruction for ID
);
    instruction iFile [0:3];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // reset to NOP (0x83), 0x00 would be CMP R0, R0 and change the flags
            for (int k = 0; k < 4; k++) begin
                iFile[k] <= 8'h83;
            end
            rData <= 8'h83;
        end
        else begin
            // write and read are separate
            //a write never blocks a fetch
            if (wEnable) begin
                iFile[wAddr] <= wData;
            end
            if (rEnable) begin
                rData <= iFile[rAddr];
            end
        end
    end

endmodule

