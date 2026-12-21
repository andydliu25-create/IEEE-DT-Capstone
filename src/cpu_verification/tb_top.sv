import cpuPkg::*;
import cpu_dpi_pkg::*;

module tb_top();

   timeunit 1ns;
   timeprecision 1ps;

   logic clk, reset;
   mailbox #(cpu_retire_trans) monToSb;
   

   cpuInf cInf(.*);
   CPU_Program_Builder pBuilder;
   tbEnv env;
   cpuTop cpu(
    .clk(clk),
    .rst_n(reset),
    .running(cInf.running),
    .clear(cInf.clear),
    .imem_we(cInf.imem_we),
    .dmem_we(cInf.dmem_we),
    .wr_addr(cInf.wr_addr),
    .wr_data(cInf.wr_data),
    .rb_sel(cInf.rb_sel),
    .core_rb_data(cInf.core_rb_data),
    .end_of_program(cInf.end_of_program),
    .pc(cInf.pc),
    .eq(),
    .lt()
   );

   assign cInf.retire_valid = cInf.running && cpu.core.ex_valid && !cInf.clear;

   assign cInf.currPC = cpu.core.ex_pc;

   assign cInf.branchTaken = cpu.core.ex_jumpTaken;

   assign cInf.regWriteFlag = cpu.core.register_file.wEnable;

   assign cInf.rdResult = cpu.core.register_file.wData;

   assign cInf.rd = cpu.core.register_file.wAddr;

   logic [7:0] retire_instr;

   // The datapath carries the PC and decoded controls into EX, but not
   // the raw instruction byte. Capture the ID byte on that same edge.
   always_ff @(posedge clk or negedge reset) begin
      if (!reset)
         retire_instr <= 8'h83;
      else if (cInf.running)
         retire_instr <= cpu.core.id_instr;
   end

   assign cInf.currInstruct = retire_instr;
   assign cInf.rs           = retire_instr[1:0];
   assign cInf.rsValue      = cpu.core.ex_opB;

   assign cInf.memWriteFlag = cInf.running && cpu.core.dmem_wEnable;
   assign cInf.memAddr      = cpu.core.ex_opB[1:0];
   assign cInf.memData      = cInf.memWriteFlag ? cpu.core.dmem_wData
                                             : cpu.core.ex_memData;

   // The scoreboard expects flags after the retiring instruction.
   // On CMP, the stored flags have not updated at the monitor's #1step sample.
   assign cInf.eq = cpu.core.ex_flagWrite ? cpu.core.alu_eq : cpu.core.eq;
   assign cInf.lt = cpu.core.ex_flagWrite ? cpu.core.alu_lt : cpu.core.lt;

   assign cInf.nextPCValid = cInf.branchTaken || (cInf.currPC != 2'd3);
   assign cInf.nextPC      = cInf.branchTaken ? cpu.core.ex_jumpTarget
                        : cInf.nextPCValid ? (cInf.currPC + 2'd1)
                                             : cInf.currPC;

   assign cInf.done = cInf.end_of_program;

   initial begin

    clk = 1'b0;
    reset = 1'b0;

    monToSb = new();
    pBuilder = new();

    cInf.running = 1'b0;
    cInf.clear = 1'b0;
    cInf.imem_we = 1'b0;
    cInf.dmem_we = 1'b0;
    cInf.wr_addr = '0;
    cInf.wr_data = '0;
    cInf.rb_sel = '0;

    env = new(cInf.retireMon, monToSb);
    env.run();

    for(int testNum = 0; testNum < 12; testNum++) begin

        // Reset CPU and reference model
        @(negedge clk);
        reset = 1'b0;
        resetReferenceModel();

        repeat(5) @(posedge clk);
        @(negedge clk);
        reset = 1'b1;

        // Select directed test
        case(testNum)
            0:  pBuilder.buildArithmeticTest();
            1:  pBuilder.buildLogicalImmediateTest();
            2:  pBuilder.buildLogicalRegisterTest();
            3:  pBuilder.buildArithmeticBoundaryTest();
            4:  pBuilder.buildShiftTest();
            5:  pBuilder.buildLoadStoreTest();
            6:  pBuilder.buildJETakenTest();
            7:  pBuilder.buildJENotTakenTest();
            8:  pBuilder.buildSignedBranchTest();
            9:  pBuilder.buildLoopTest();
            10: pBuilder.buildNOPTest();
            11: pBuilder.buildNaturalCompletionTest();
        endcase

        $display("\n===== Executing Test %0d =====", testNum + 1);

        env.sB.loadProgram(pBuilder.Program);

        // Populate instruction memory
        for(int i = 0; i < 4; i++) begin
            @(negedge clk);
            cInf.imem_we = 1'b1;
            cInf.wr_addr = i[2:0];
            cInf.wr_data = pBuilder.Program[i];
        end

        @(negedge clk);
        cInf.imem_we = 1'b0;

        // Start execution
        cInf.running = 1'b1;
        cInf.clear = 1'b1;

        @(negedge clk);
        cInf.clear = 1'b0;

        // Wait for completion
        wait(cInf.end_of_program == 1'b1);

        @(negedge clk);
        cInf.running = 1'b0;

        // Allow scoreboard processing
        repeat(5) @(negedge clk);

        $display("Test %0d completed.", testNum + 1);

    end

    // Cumulative scoreboard results
    env.sB.summary();

    // Cumulative functional coverage results
    env.rMon.coverageSummary();

    if(env.sB.num_fail != 0)
        $fatal(1, "CPU regression failed.");

    $finish;

   end

   always #10ns clk = ~clk;

   
endmodule











