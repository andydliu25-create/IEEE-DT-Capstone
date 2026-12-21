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

   initial begin // assumes active low reset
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
      resetReferenceModel();

      pBuilder.buildArithmeticTest();
      env.sB.loadProgram(pBuilder.Program);
      
      repeat(5) @(posedge clk);
      @(negedge clk);

      reset = 1'b1;

      // Populate instruction memory
      for(int i = 0; i < 4; i++) begin
         @(negedge clk);
         cInf.imem_we = 1'b1;
         cInf.wr_addr = i;
         cInf.wr_data = pBuilder.Program[i];
      end

      @(negedge clk);
      cInf.imem_we = 1'b0;

      // Start execution
      cInf.running = 1'b1;
      cInf.clear = 1'b1;

      @(negedge clk);
      cInf.clear = 1'b0;

      // Wait for program completion
      wait(cInf.end_of_program == 1'b1);

      @(negedge clk);
      cInf.running = 1'b0;

      // Allow scoreboard processing
      repeat(5) @(negedge clk);

      env.sB.summary();

      $finish;

   end

   always #10ns clk = ~clk;

   
endmodule











