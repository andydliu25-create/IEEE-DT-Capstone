
class retire_monitor;
    virtual cpuInf.retireMon rMon;
    mailbox #(cpu_retire_trans) monToSb;

    function new(virtual cpuInf.retireMon rMon, mailbox #(cpu_retire_trans) monToSb);
      this.rMon = rMon;
      this.monToSb = monToSb;
    endfunction

    task run();
      cpu_retire_trans temp;

      forever begin
        @(rMon.cbRetireMon);
        if(rMon.cbRetireMon.retire_valid && !rMon.reset) begin
           temp = new(rMon.cbRetireMon.currPC, rMon.cbRetireMon.currInstruct, rMon.cbRetireMon.nextPC, rMon.cbRetireMon.rs, rMon.cbRetireMon.rd, 
        rMon.cbRetireMon.rsValue, rMon.cbRetireMon.rdResult, rMon.cbRetireMon.memAddr, rMon.cbRetireMon.memData, rMon.cbRetireMon.eq, 
        rMon.cbRetireMon.lt);
           monToSb.put(temp); 
            
        end
        
      end
    endtask
endclass









