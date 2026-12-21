

module resetAssert(
    input logic clk, reset, EQ, LT, DONE,
    input logic [7:0] register [0:3],
    input logic [7:0] dMem [0:3],
    input logic [7:0] iMem [0:3],
    input logic [1:0] PC
);
    
    assert property(@(posedge clk) reset == 1'b0 |=> 
        (register == '{default: 0} && dMem == '{default: 0} && iMem == '{8'h83, 8'h83, 8'h83, 8'h83}
        && PC == 2'b0 && EQ == 1'b0 && LT == 1'b0 && DONE == 1'b0));
   
endmodule



module regIntegrityAssert(
    input logic clk, reset, regWriteFlag,
    input logic [1:0] rd,
    input logic [7:0] rdResult,
    input logic [7:0] registers [0:3]
);

    
    for(genvar i = 0; i < 4; i++) begin
        assert property(@(posedge clk) disable iff(!reset) (reset && (!regWriteFlag || rd != i)) |=> $stable(registers[i]));
        assert property(@(posedge clk) disable iff(!reset) (reset && regWriteFlag && rd == i) |=> registers[i] == $past(rdResult));
    end


endmodule


module memIntegrity(
    input logic clk, reset, runMode, dmemWriteEnable, imemWriteEnable, spiDmemWriteEnable,
    input logic [1:0] dmemWriteAddr, imemWriteAddr,
    input logic [7:0] dmemWriteData, imemWriteData,
    input logic [7:0] dmem [0:3],
    input logic [7:0] imem [0:3]
);

    for(genvar i = 0; i < 4; i++) begin
        assert property(@(posedge clk) disable iff(!reset) (reset && dmemWriteEnable && dmemWriteAddr == i) |=> (dmem[i] == $past(dmemWriteData, 1)));
        assert property(@(posedge clk) disable iff(!reset) (reset && (!dmemWriteEnable || dmemWriteAddr != i)) |=> $stable(dmem[i]));
    end

    for(genvar i = 0; i < 4; i++) begin
        assert property(@(posedge clk) disable iff(!reset) (reset && imemWriteEnable && imemWriteAddr == i) |=> (imem[i] == $past(imemWriteData, 1)));
        assert property(@(posedge clk) disable iff(!reset) (reset && (!imemWriteEnable || imemWriteAddr != i)) |=> $stable(imem[i]));
    end

    assert property(@(posedge clk) disable iff(!reset) (reset && runMode) |-> (!imemWriteEnable && !spiDmemWriteEnable));



endmodule



module instructCorrect(
    input logic clk, reset, fetchValid,
    input logic [1:0] pc,
    input logic [7:0] fetchedInstruct,
    input logic [7:0] iMem [0:3]
);

    assert property(@(posedge clk) disable iff (!reset) (reset == 1'b1 && fetchValid == 1'b1) |=> $past(iMem[pc], 1) == fetchedInstruct);


endmodule


module cmpCorrect(
    input logic clk, reset, start, executeValid, eq, lt, flagWrite,
    input logic [7:0] rdValue, rbValue
);

    assert property(@(posedge clk) disable iff (!reset)
 (reset && !start && executeValid && flagWrite)
        |=> eq == ($signed($past(rdValue, 1)) == $signed($past(rbValue, 1))) && lt == ($signed($past(rdValue, 1)) < $signed($past(rbValue, 1))));


    assert property(@(posedge clk) disable iff (!reset)
 ((reset && !start) && (!executeValid || !flagWrite))
        |=> $stable(eq) && $stable(lt));    




endmodule


module pcCorrect(
    input logic clk, reset, start, runMode, fetchValid, executeValid, eq, lt, isJE, isJL, jumpTaken,
    input logic [1:0] pc, exPC,
    input logic [3:0] offset
);

    assert property(@(posedge clk) disable iff(!reset) reset |-> (jumpTaken == (runMode && executeValid && ((isJE && eq) || (isJL && lt)))));

    assert property(@(posedge clk) disable iff(!reset) (reset && !start && jumpTaken) |=> fetchValid &&
        (pc == ($past(exPC) + 2'd1 + $past(offset[1:0]))));

    assert property(@(posedge clk) disable iff(!reset) (reset && !start && runMode && fetchValid && !jumpTaken && pc < 3)
        |=> pc == $past(pc) + 1'b1 && fetchValid == 1'b1);

    assert property(@(posedge clk) disable iff(!reset) (reset && !start && runMode && fetchValid && !jumpTaken && pc == 3)
        |=> pc == 2'd3 && fetchValid == 1'b0);

    assert property(@(posedge clk) disable iff(!reset) (reset && !start && !jumpTaken && (!runMode || !fetchValid)) 
        |=> $stable(pc) && $stable(fetchValid));
endmodule



module completionCorrect(
    input logic clk, reset, runMode,
    input logic fetchValid, idValid, exValid,
    input logic done, regWriteFlag, memWriteFlag
);
    assert property(@(posedge clk) disable iff(!reset) reset |-> (done == (runMode && !fetchValid && !idValid && !exValid)));
    assert property(@(posedge clk) disable iff(!reset) reset && done |-> !regWriteFlag && !memWriteFlag);
endmodule



module startCorrect(
    input logic clk, reset, start, runMode, eq, lt, done, executeValid, regWriteFlag, memWriteFlag, iMemWriteEnable, dMemWriteEnable, idValid, exValid, fetchValid,
    input logic [1:0] pc,
    input logic [7:0] registers [0:3],
    input logic [7:0] iMem [0:3],
    input logic [7:0] dMem [0:3]
);

    assert property(@(posedge clk) disable iff (!reset) (reset && start) |=> (pc == 2'd0 && !eq && !lt && !done && runMode && !idValid && !exValid && fetchValid));
    
    for(genvar i = 0; i < 4; i++) begin
        assert property(@(posedge clk) disable iff (!reset) (reset && start) |=> $stable(registers[i]));
        assert property(@(posedge clk) disable iff (!reset) (reset && start && !iMemWriteEnable) |=> $stable(iMem[i]));
        assert property(@(posedge clk) disable iff (!reset) (reset && start && !dMemWriteEnable) |=> $stable(dMem[i]));
    end

    assert property(@(posedge clk) disable iff (!reset) (reset && !runMode) |-> (!executeValid && !regWriteFlag && !memWriteFlag));


endmodule

module pipelineCorrect(
    input logic clk, reset, start, runMode,
    input logic fetchValid, idValid, exValid,
    input logic jumpTaken, flush,
    input logic regWriteFlag, memWriteFlag
);

    // Flush must occur when a branch is taken
    assert property(@(posedge clk) disable iff(!reset)
        reset |-> (flush == jumpTaken));

    // Taken branch must invalidate younger instructions
    assert property(@(posedge clk) disable iff(!reset)
        (reset && !start && runMode && jumpTaken)
        |=> (!idValid && !exValid));

    // Normal pipeline validity propagation
    assert property(@(posedge clk) disable iff(!reset)
        (reset && !start && runMode && !flush)
        |=> (idValid == $past(fetchValid)) &&
            (exValid == $past(idValid)));

    // Invalid EX instructions must not modify registers or DMEM
    assert property(@(posedge clk) disable iff(!reset)
        (reset && !exValid)
        |-> (!regWriteFlag && !memWriteFlag));

endmodule

module forwardingCorrect(
    input logic clk, reset,
    input logic exValid, exRegWrite,
    input logic usesA, usesB, fwdA, fwdB,
    input logic [1:0] exRD, idRA, idRB,
    input logic [7:0] exResult, idOpA, idOpB,
    input logic [7:0] forwardOpA, forwardOpB
);

    // Forwarding decision for operand A
    assert property(@(posedge clk) disable iff(!reset)
        reset |-> 
        (fwdA == (exValid && exRegWrite && usesA && (exRD == idRA))));

    // Forwarding decision for operand B
    assert property(@(posedge clk) disable iff(!reset)
        reset |->
        (fwdB == (exValid && exRegWrite && usesB && (exRD == idRB))));

    // Forwarding multiplexer correctness for operand A
    assert property(@(posedge clk) disable iff(!reset)
        reset |-> (forwardOpA == (fwdA ? exResult : idOpA)));

    // Forwarding multiplexer correctness for operand B
    assert property(@(posedge clk) disable iff(!reset)
        reset |-> (forwardOpB == (fwdB ? exResult : idOpB)));

endmodule




// 1. Reset initialization
bind cpuTop resetAssert rAssert(
    .clk(clk),
    .reset(rst_n),
    .EQ(eq),
    .LT(lt),
    .DONE(end_of_program),
    .register(core.register_file.register),
    .dMem(core.memory_file.memory),
    .iMem(core.instruction_memory.iFile),
    .PC(pc)
);


// 2. Register integrity
bind regFile regIntegrityAssert rIntegrityAssert(
    .clk(clk),
    .reset(rst_n),
    .regWriteFlag(wEnable),
    .rd(wAddr),
    .rdResult(wData),
    .registers(register)
);


// 3. Memory integrity
bind pipelined_datapath memIntegrity mIntegrity(
    .clk(clk),
    .reset(rst_n),
    .runMode(running),
    .dmemWriteEnable(dmem_wEnable),
    .imemWriteEnable(instruction_memory.wEnable),
    .spiDmemWriteEnable(dmem_we && !running),
    .dmemWriteAddr(dmem_wAddr),
    .imemWriteAddr(instruction_memory.wAddr),
    .dmemWriteData(dmem_wData),
    .imemWriteData(instruction_memory.wData),
    .dmem(memory_file.memory),
    .imem(instruction_memory.iFile)
);


// 4. Instruction fetch correctness
bind instructFile instructCorrect iCorrect(
    .clk(clk),
    .reset(rst_n),
    .fetchValid(rEnable),
    .pc(rAddr),
    .fetchedInstruct(rData),
    .iMem(iFile)
);


// 5. Comparison flag integrity
bind pipelined_datapath cmpCorrect cCorrect(
    .clk(clk),
    .reset(rst_n),
    .start(clear),
    .executeValid(running && ex_valid),
    .eq(eq),
    .lt(lt),
    .flagWrite(ex_flagWrite),
    .rdValue(ex_opA),
    .rbValue(ex_opB)
);


// 6. PC and branch correctness
bind pipelined_datapath pcCorrect pCorrect(
    .clk(clk),
    .reset(rst_n),
    .start(clear),
    .runMode(running),
    .fetchValid(fetchValid),
    .executeValid(ex_valid),
    .eq(eq),
    .lt(lt),
    .isJE(ex_isJE),
    .isJL(ex_isJL),
    .pc(pc),
    .exPC(ex_pc),
    .offset(ex_offset),
    .jumpTaken(ex_jumpTaken)
);


// 7. Program completion correctness
bind pipelined_datapath completionCorrect completionAssert(
    .clk(clk),
    .reset(rst_n),
    .runMode(running),
    .fetchValid(fetchValid),
    .idValid(id_valid),
    .exValid(ex_valid),
    .done(end_of_program),
    .regWriteFlag(register_file.wEnable),
    .memWriteFlag(running && memory_file.wEnable)
);


bind pipelined_datapath startCorrect sCorrect(
    .clk(clk),
    .reset(rst_n),
    .start(clear),
    .runMode(running),
    .eq(eq),
    .lt(lt),
    .done(end_of_program),
    .executeValid(running && ex_valid),
    .regWriteFlag(register_file.wEnable),
    .memWriteFlag(running && memory_file.wEnable),
    .iMemWriteEnable(instruction_memory.wEnable),
    .dMemWriteEnable(dmem_wEnable),
    .idValid(id_valid),
    .exValid(ex_valid),
    .fetchValid(fetchValid),
    .pc(pc),
    .registers(register_file.register),
    .iMem(instruction_memory.iFile),
    .dMem(memory_file.memory)
);

// 9. Pipeline correctness
bind pipelined_datapath pipelineCorrect pipelineAssert(
    .clk(clk),
    .reset(rst_n),
    .start(clear),
    .runMode(running),
    .fetchValid(fetchValid),
    .idValid(id_valid),
    .exValid(ex_valid),
    .jumpTaken(ex_jumpTaken),
    .flush(flush),
    .regWriteFlag(register_file.wEnable),
    .memWriteFlag(running && memory_file.wEnable)
);


// 10. Forwarding correctness
bind pipelined_datapath forwardingCorrect forwardingAssert(
    .clk(clk),
    .reset(rst_n),
    .exValid(ex_valid),
    .exRegWrite(ex_regWrite),
    .usesA(id_usesA),
    .usesB(id_usesB),
    .fwdA(fwdA),
    .fwdB(fwdB),
    .exRD(ex_regDest),
    .idRA(regReadAddr1),
    .idRB(regReadAddr2),
    .exResult(ex_result),
    .idOpA(id_opA),
    .idOpB(id_opB),
    .forwardOpA(forward_opA),
    .forwardOpB(forward_opB)
);




