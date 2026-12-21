
class tbEnv;
  retire_monitor rMon;
  cpu_scoreboard sB;
  

  function new(virtual cpuInf.retireMon rMon, mailbox #(cpu_retire_trans) monToSb);
    this.rMon = new(rMon, monToSb);
    sB = new(monToSb);
  endfunction


  task run();
    fork
        rMon.run();
        sB.run();
    join_none

  endtask
endclass









