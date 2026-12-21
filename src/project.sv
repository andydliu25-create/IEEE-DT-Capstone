/*
 * Copyright (c) 2026 IEEE at UCLA Digital Tapeout
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Tiny Tapeout top level: 8-bit pipelined CPU loaded and controlled over SPI
//
// tt_um_dt_processor
//   spi_slave  SPI pins <-> write pulses, START pulse, readback select
//   mode_ctrl  LOAD / RUN / DONE, from START and end_of_program
//   cpuTop     the CPU core (pipelined_datapath), SPI write gating, readback mux
//
// Pins
//   uio[0] = cs_n (in), uio[1] = mosi (in), uio[2] = miso (out), uio[3] = sclk (in)
//   uo_out = status byte, also readable over SPI at 0x30
//   ui_in  = unused
//
// Status byte: {2'b00, pc[1:0], lt, eq, done, running}
module tt_um_dt_processor (
    input wire [7:0] ui_in,       // dedicated inputs (unused)
    output wire [7:0] uo_out,     // dedicated outputs (status byte)
    input wire [7:0] uio_in,      // IOs: input path
    output wire [7:0] uio_out,    // IOs: output path
    output wire [7:0] uio_oe,     // IOs: enable path (1 = output)
    input wire ena,               // high when the design is selected (unused)
    input wire clk,
    input wire rst_n              // active low
);

    localparam logic [1:0] REGION_SYS = 2'b11;

    // SPI pins
    logic spi_cs_n, spi_mosi, spi_sclk, spi_miso;

    assign spi_cs_n = uio_in[0];
    assign spi_mosi = uio_in[1];
    assign spi_sclk = uio_in[3];

    // spi_slave <-> core
    logic [7:0] rb_data;          // byte shifted out on a read
    logic [4:0] rb_sel;           // {region, index} of a read
    logic [2:0] wr_addr;
    logic [7:0] wr_data;
    logic imem_we, dmem_we, start_pulse;

    // mode_ctrl <-> core
    logic clear, running, done, end_of_program;

    // core status
    logic [1:0] pc;
    logic eq, lt;
    logic [7:0] core_rb_data;     // DMEM (0x1x) / register (0x2x) readback
    logic [7:0] status;

    spi_slave u_spi (
        .clk(clk),
        .rst_n(rst_n),
        .sclk(spi_sclk),
        .cs_n(spi_cs_n),
        .mosi(spi_mosi),
        .miso(spi_miso),
        .rb_data(rb_data),
        .rb_sel(rb_sel),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .imem_we(imem_we),
        .dmem_we(dmem_we),
        .start_pulse(start_pulse)
    );

    mode_ctrl u_mode (
        .clk(clk),
        .rst_n(rst_n),
        .start_pulse(start_pulse),
        .end_of_program(end_of_program),
        .clear(clear),
        .running(running),
        .done(done)
    );

    cpuTop u_cpu (
        .clk(clk),
        .rst_n(rst_n),
        .running(running),
        .clear(clear),
        .imem_we(imem_we),
        .dmem_we(dmem_we),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .rb_sel(rb_sel),
        .core_rb_data(core_rb_data),
        .end_of_program(end_of_program),
        .pc(pc),
        .eq(eq),
        .lt(lt)
    );

    // status byte lives here, cpuTop returns 0 for the SYS region
    assign status = {2'b00, pc, lt, eq, done, running};
    assign rb_data = (rb_sel[4:3] == REGION_SYS) ? status : core_rb_data;

    // outputs: only uio[2] (miso) is driven
    assign uo_out = status;
    assign uio_out = {5'b0, spi_miso, 2'b0};
    assign uio_oe = 8'b0000_0100;

    // unused inputs, tied off for lint
    wire _unused = &{ena, ui_in, uio_in[7:4], uio_in[2], 1'b0};

endmodule
