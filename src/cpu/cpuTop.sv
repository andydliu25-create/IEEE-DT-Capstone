import cpuPkg::*;

// this file is the CPU core as seen from top level / SPI slave
// wraps the datapath, blocks SPI writes while a program runs, picks the readback byte
module cpuTop (
    input logic clk,
    input logic rst_n,

    // from mode_ctrl
    input logic running,
    input logic clear,

    // from spi_slave
    input logic imem_we,          // write pulse for IMEM (region 00)
    input logic dmem_we,          // write pulse for DMEM (region 01)
    input logic [2:0] wr_addr,    // command index, only [1:0] used
    input logic [7:0] wr_data,
    input logic [4:0] rb_sel,     // {region, index} of a read
    output logic [7:0] core_rb_data,

    // to mode_ctrl and the status byte
    output logic end_of_program,
    output pcType pc,
    output logic eq,
    output logic lt
);

    localparam logic [1:0] REGION_DMEM = 2'b01;
    localparam logic [1:0] REGION_REG = 2'b10;

    regType reg_rbData;           // R[rb_sel[1:0]]
    regType dmem_rbData;          // DMEM[rb_sel[1:0]]

    pipelined_datapath core (
        .clk(clk),
        .rst_n(rst_n),
        .running(running),
        .clear(clear),
        // PHYSICAL DESIGN: removed the duplicate !running gate on imem_we / dmem_we (max-slew fix)
        // SPI can only change the program or DMEM while the CPU is stopped (gated with !running in the datapath)
        .imem_we(imem_we),
        .dmem_we(dmem_we),
        .spi_wAddr(wr_addr[1:0]),
        .spi_wData(wr_data),
        .rbIdx(rb_sel[1:0]),
        .reg_rbData(reg_rbData),
        .dmem_rbData(dmem_rbData),
        .pc(pc),
        .eq(eq),
        .lt(lt),
        .end_of_program(end_of_program)
    );

    // picks the byte sent back over SPI on a read --> DMEM (0x1x) or a register (0x2x)
    // anything else returns 0, I put our status byte (0x30) at the top level
    always_comb begin
        case (rb_sel[4:3])
            REGION_DMEM: core_rb_data = dmem_rbData;
            REGION_REG: core_rb_data = reg_rbData;
            default: core_rb_data = 8'h00;
        endcase
    end

endmodule