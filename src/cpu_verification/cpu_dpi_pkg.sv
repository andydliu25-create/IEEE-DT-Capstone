
package cpu_dpi_pkg;
   import "DPI-C" function void startReferenceModel();
   import "DPI-C" function int preloadDataMemory(
    input byte unsigned addr,
    input byte unsigned data
);
   import "DPI-C" function void resetReferenceModel();
   import "DPI-C" function int instructionCount();
   import "DPI-C" function int processInstruct(input byte unsigned retiredPC,
        input byte unsigned raw_instruction,
        output byte unsigned expNextPC,
        output bit expRegWriteFlag,
        output byte unsigned expDestReg,
        output byte unsigned expRegValue,
        output bit expMemWriteFlag,
        output byte unsigned expMemAddr,
        output byte unsigned expMemData,
        output bit expDone,
        output bit expEQ,
        output bit expLT,
        output bit expBranchTaken);
   



endpackage












