
import cpuPkg::*;


class retire_monitor;
    virtual cpuInf.retireMon rMon;
    mailbox #(cpu_retire_trans) monToSb;
    cpu_retire_trans covTemp;

    function new(virtual cpuInf.retireMon rMon, mailbox #(cpu_retire_trans) monToSb);
      cGroup = new;
      this.rMon = rMon;
      this.monToSb = monToSb;
    endfunction

        covergroup cGroup;
      cp_opcode: coverpoint covTemp.InstructOp {
        bins allInstructs[] = {ADD, SUB, AND, OR, XOR, ADDI, SUBI, ANDI, ORI, XORI, LW, SW, CMP, JE, JL, SHIFT, NOP};
      }
      cp_rs: coverpoint covTemp.rs iff (covTemp.InstructOp inside {ADD, SUB, AND, OR, XOR, CMP, LW, SW}) {
        bins allRegs[] = {[0:3]};
      }
      cp_rd: coverpoint covTemp.rd iff(covTemp.regWriteFlag) {
        bins allPCs[] = {[0:3]};
      }
      cp_immediate: coverpoint covTemp.currInstruct[1:0] iff(covTemp.InstructOp == ADDI || covTemp.InstructOp == SUBI || covTemp.InstructOp == ANDI || covTemp.InstructOp == ORI || covTemp.InstructOp == XORI) {
        bins allImms[] = {[0:3]};
      }
      cp_shiftmode: coverpoint covTemp.currInstruct[1:0] iff (covTemp.InstructOp == SHIFT) {
        bins allModes[] = {[0:2]};
      }
      cp_cmpResult: coverpoint {covTemp.eq, covTemp.lt} iff (covTemp.InstructOp == CMP) {
        bins equal = {2'b10};
        bins less = {2'b01};
        bins greater = {2'b00};
      }
      cp_memAddr: coverpoint covTemp.memAddr iff(covTemp.InstructOp == LW || covTemp.InstructOp == SW) {
        bins all[] = {[0:3]};
      }
      cp_branchTaken: coverpoint covTemp.branchTaken iff (covTemp.InstructOp inside {JE, JL}) {
        bins taken = {1};
        bins notTaken = {0};
      }
      cp_instructImmedCross: cross cp_opcode, cp_immediate {
        ignore_bins nonImmediate = binsof(cp_opcode) intersect {
            ADD, SUB, AND, OR, XOR, LW, SW,
            CMP, JE, JL, SHIFT, NOP
        };
      }

      // Memory instructions x Memory addresses
      cp_instructMemAddrCross: cross cp_opcode, cp_memAddr {
          ignore_bins nonMemory = binsof(cp_opcode) intersect {
              ADD, SUB, AND, OR, XOR,
              ADDI, SUBI, ANDI, ORI, XORI,
              CMP, JE, JL, SHIFT, NOP
          };
      }

      // Branch instructions x Branch outcomes
      cp_instructBranchCross: cross cp_opcode, cp_branchTaken {
          ignore_bins nonBranch = binsof(cp_opcode) intersect {
              ADD, SUB, AND, OR, XOR,
              ADDI, SUBI, ANDI, ORI, XORI,
              LW, SW, CMP, SHIFT, NOP
          };
      }
      
    endgroup

    task run();
      cpu_retire_trans temp;

      forever begin
        @(rMon.cbRetireMon);
        if(rMon.cbRetireMon.retire_valid && rMon.cbRetireMon.reset) begin
           temp = new(rMon.cbRetireMon.currPC, rMon.cbRetireMon.currInstruct, rMon.cbRetireMon.nextPC, rMon.cbRetireMon.rs, rMon.cbRetireMon.rd, 
        rMon.cbRetireMon.rsValue, rMon.cbRetireMon.rdResult, rMon.cbRetireMon.memAddr, rMon.cbRetireMon.memData, rMon.cbRetireMon.eq, 
        rMon.cbRetireMon.lt, rMon.cbRetireMon.memWriteFlag, rMon.cbRetireMon.regWriteFlag, rMon.cbRetireMon.branchTaken, rMon.cbRetireMon.nextPCValid);
           covTemp = temp;
           cGroup.sample();
           monToSb.put(temp); 
        end
        
      end
    endtask

    function void coverageSummary();

      $display("========== Functional Coverage Summary ==========");

      $display("Instruction Coverage       : %0.2f%%", cGroup.cp_opcode.get_inst_coverage());
      $display("Source Register Coverage   : %0.2f%%", cGroup.cp_rs.get_inst_coverage());
      $display("Destination Reg Coverage   : %0.2f%%", cGroup.cp_rd.get_inst_coverage());
      $display("Immediate Coverage         : %0.2f%%", cGroup.cp_immediate.get_inst_coverage());
      $display("Shift Mode Coverage        : %0.2f%%", cGroup.cp_shiftmode.get_inst_coverage());
      $display("Comparison Coverage        : %0.2f%%", cGroup.cp_cmpResult.get_inst_coverage());
      $display("Memory Address Coverage    : %0.2f%%", cGroup.cp_memAddr.get_inst_coverage());
      $display("Branch Outcome Coverage    : %0.2f%%", cGroup.cp_branchTaken.get_inst_coverage());

      $display("Immediate Cross Coverage   : %0.2f%%", cGroup.cp_instructImmedCross.get_inst_coverage());
      $display("Memory Cross Coverage      : %0.2f%%", cGroup.cp_instructMemAddrCross.get_inst_coverage());
      $display("Branch Cross Coverage      : %0.2f%%", cGroup.cp_instructBranchCross.get_inst_coverage());

      $display("-------------------------------------------------");
      $display("Overall Functional Coverage: %0.2f%%", cGroup.get_inst_coverage());
      $display("=================================================");

    endfunction
endclass









