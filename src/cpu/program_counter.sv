import cpuPkg::*;

// program counter (IF stage)
// holds the IMEM slot being fetched this cycle and decides the next one
// removed signals like freeze, take_branch, offset (target is now computed in EX from ex_pc)
module program_counter (
    input logic clk,
    input logic rst_n,
    input logic clear,            
    input logic running,          
    input logic stall,            // load-use stall --> hold PC so the same slot is fetched again
    input logic jumpTaken,        // taken JE / JL in EX --> load jumpTarget
    input pcType jumpTarget,      // ex_pc + 1 + offset, computed in EX
    output pcType pc,             // slot being fetched this cycle
    output logic fetchValid       // 0 once slot 3 has been fetched --> IF sends bubbles
);

    logic fetchStopped;           // set after slot 3 is fetched bc our 2-bit PC can't count past 3

    // precedence (we can decide later) clear > jump > normal advance
    // a taken jump beats a stall (the stalled instruction is being flushed anyway)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc <= '0;
            fetchStopped <= 1'b0;
        end
        else if (clear) begin
            pc <= '0;
            fetchStopped <= 1'b0;
        end
        // PHYSICAL DESIGN: dropped running from the jump branch to cut fanout on running (max-slew fix)
        else if (jumpTaken) begin   // jumpTaken already needs ex_valid, which is only 1 while running
            // jump --> go to the target and start fetching again, even if fetch had stopped
            pc <= jumpTarget;
            fetchStopped <= 1'b0;
        end
        else if (running && !stall && !fetchStopped) begin
            // normal advance --> slot 3 is the last one, so stop there instead of wrapping to 0
            if (pc == 2'd3) begin
                fetchStopped <= 1'b1;
            end
            else begin
                pc <= pc + 2'd1;
            end
        end
    end

    assign fetchValid = !fetchStopped;

endmodule