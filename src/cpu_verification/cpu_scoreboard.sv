import cpu_dpi_pkg::*;

class cpu_scoreboard;
    mailbox #(cpu_retire_trans) monTrans;
    int num_pass;
    int num_fail;
    int total_instructions;

    logic [7:0] expectedProgram [0:3];
    bit programLoaded = 0;

    function new(mailbox #(cpu_retire_trans) monTrans);
        this.num_pass = 0;
        this.num_fail = 0;
        this.monTrans = monTrans;
        this.total_instructions = 0;
    endfunction

    function void loadProgram(input logic [7:0] programData [0:3]);
        foreach(expectedProgram[i])
            expectedProgram[i] = programData[i];

        programLoaded = 1'b1;
    endfunction

    task run();
        byte unsigned expNextPC, expDestReg, expRegValue, expMemAddr, expMemData;
        bit expRegWriteFlag, expMemWriteFlag, expDone;
        bit expEQ, expLT, expBranchTaken;

        cpu_retire_trans temp;
        int retStatus;
        bit failed;

        forever begin
            monTrans.get(temp);
            total_instructions++;

            if(!programLoaded || $isunknown({temp.currPC, temp.currInstruct})) begin
                num_fail++;
                $fatal(1, "Program not loaded or unknown retirement signals.");
            end

            if(temp.currInstruct !== expectedProgram[temp.currPC]) begin
                num_fail++;
                $fatal(1, "Incorrect instruction retired at PC %0h.", temp.currPC);
            end

            retStatus = processInstruct(
                temp.currPC,
                temp.currInstruct,
                expNextPC,
                expRegWriteFlag,
                expDestReg,
                expRegValue,
                expMemWriteFlag,
                expMemAddr,
                expMemData,
                expDone,
                expEQ,
                expLT,
                expBranchTaken
            );

            failed = 1'b0;

            if(retStatus != 0) begin
                num_fail++;

                if(retStatus == -1)
                    $fatal(1, "Retired PC mismatch at PC %0h.", temp.currPC);
                else if(retStatus == -2)
                    $fatal(1, "Unexpected retirement after program completion.");
                else
                    $fatal(1, "Unexpected reference model error: %0d", retStatus);
            end

            // Register write verification
            if(temp.regWriteFlag !== expRegWriteFlag) begin
                failed = 1'b1;
                $error("There is a mismatch on register write between actual and expected.");
            end
            else if(expRegWriteFlag) begin
                if(temp.rd !== expDestReg) begin
                    failed = 1'b1;
                    $error("There is a mismatch in destination register index. Expected: %0h, Actual: %0h",
                           expDestReg, temp.rd);
                end
                else if(temp.rdResult !== expRegValue) begin
                    failed = 1'b1;
                    $error("There is a mismatch in the result stored in destination register. Expected value: %0h, Actual value: %0h",
                           expRegValue, temp.rdResult);
                end
            end

            // Memory write verification
            if(temp.memWriteFlag !== expMemWriteFlag) begin
                failed = 1'b1;
                $error("There is a mismatch on memory write between actual and expected.");
            end
            else if(expMemWriteFlag) begin
                if(temp.memAddr !== expMemAddr) begin
                    failed = 1'b1;
                    $error("There is a mismatch in memory address. Expected: %0h, Actual: %0h",
                           expMemAddr, temp.memAddr);
                end
                else if(temp.memData !== expMemData) begin
                    failed = 1'b1;
                    $error("There is a mismatch in the result stored at memory address. Expected value: %0h, Actual value: %0h",
                           expMemData, temp.memData);
                end
            end

            // Comparison flag verification
            if(temp.eq !== expEQ || temp.lt !== expLT) begin
                failed = 1'b1;
                $error("There is a mismatch in eq flag and/or lt flag.");
            end

            // Branch outcome verification
            if(temp.branchTaken !== expBranchTaken) begin
                failed = 1'b1;
                $error("There is a mismatch between whether branch is taken or not.");
            end

            // Architectural next PC verification
            if(temp.nextPC !== expNextPC) begin
                failed = 1'b1;
                $error("There is a mismatch in the expected and actual next PC. The actual next PC: %0h and expected next PC: %0h",
                       temp.nextPC, expNextPC);
            end

            // Architectural program completion verification
            if(temp.nextPCValid !== !expDone) begin
                failed = 1'b1;
                $error("Mismatch in architectural program completion.");
            end

            // Update scoreboard statistics
            if(failed) num_fail++;
            else num_pass++;

        end
    endtask

    function void summary();
        $display("===== CPU Verification Summary =====");
        $display("There were a total of %0d transactions.", total_instructions);
        $display("There were a total of %0d passes.", num_pass);
        $display("There were a total of %0d fails.", num_fail);
    endfunction

endclass



