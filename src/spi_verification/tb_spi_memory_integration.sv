`timescale 1ns/1ps

// connect the actual spi slave, mode controller, register file, and dmem.
// the cpu datapath is still being worked on, so the test drives the
// intended ex/wb controls itself rather than pretending to execute a program.
module tb_spi_memory_integration;
    logic clk = 0;
    always #10 clk = ~clk; // 50 mhz system clock

    logic rst_n = 0;
    logic sclk = 0, cs_n = 1, mosi = 0;
    wire miso;
    logic [7:0] rb_data;
    wire [4:0] rb_sel;
    wire [2:0] wr_addr;
    wire [7:0] wr_data;
    wire imem_we, spi_dmem_we, start_pulse;

    spi_slave spi (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .cs_n(cs_n), .mosi(mosi), .miso(miso),
        .rb_data(rb_data), .rb_sel(rb_sel),
        .wr_addr(wr_addr), .wr_data(wr_data),
        .imem_we(imem_we), .dmem_we(spi_dmem_we),
        .start_pulse(start_pulse)
    );

    logic end_of_program = 0;
    wire running, done, clear;

    mode_ctrl ctrl (
        .clk(clk), .rst_n(rst_n),
        .start_pulse(start_pulse),
        .end_of_program(end_of_program),
        .clear(clear), .running(running), .done(done)
    );

    // stand-ins for the datapath's store and writeback controls.
    // the memory and register storage below are real rtl, not mock arrays.
    logic cpu_store_we = 0;
    logic [1:0] cpu_store_addr = 0, cpu_load_addr = 0;
    logic [7:0] cpu_store_data = 0;
    logic cpu_wb_we = 0;
    logic [1:0] cpu_wb_addr = 0;
    logic [7:0] cpu_wb_data = 0;
    logic [1:0] cpu_ra = 0, cpu_rb = 0;
    wire [7:0] cpu_load_data, cpu_op_a, cpu_op_b;
    wire [7:0] dm_rb_data, reg_rb_data;

    // spi readback shares the cpu read ports, same as pipelined_datapath:
    // not running --> regFile port 2 and the memFile read port follow rb_sel,
    // running --> they belong to the cpu, so register/dmem readback is only
    // meaningful once the program is done (status reads work any time)
    wire [1:0] dm_raddr = running ? cpu_load_addr : rb_sel[1:0];
    wire [1:0] rf_raddr2 = running ? cpu_rb : rb_sel[1:0];
    assign dm_rb_data = cpu_load_data;
    assign reg_rb_data = cpu_op_b;

    // this mux/gating models the intended integration from the team doc.
    // in run, the cpu owns the one dmem write port. while stopped it
    // belongs to spi (the actual datapath must implement this too).
    wire spi_write_allowed = spi_dmem_we && !running;
    wire cpu_store_allowed = cpu_store_we && running;
    wire dm_we = spi_write_allowed || cpu_store_allowed;
    wire [1:0] dm_waddr = running ? cpu_store_addr : wr_addr[1:0];
    wire [7:0] dm_wdata = running ? cpu_store_data : wr_data;
    wire rf_we = cpu_wb_we && running;

    memFile dmem (
        .clk(clk), .rst_n(rst_n),
        .wEnable(dm_we), .wAddr(dm_waddr), .wData(dm_wdata),
        .rAddr(dm_raddr), .rData(cpu_load_data)
    );

    regFile regs (
        .clk(clk), .rst_n(rst_n),
        .wEnable(rf_we), .wAddr(cpu_wb_addr), .wData(cpu_wb_data),
        .rAddr1(cpu_ra), .rData1(cpu_op_a),
        .rAddr2(rf_raddr2), .rData2(cpu_op_b)
    );

    // for this test we're only checking the running/done status bits.
    // pc and the comparison flags aren't implemented in this harness,
    // so their corresponding status bits are held at zero.
    wire [7:0] status = {6'b0, done, running};

    // same region selection as the proposed cpu/top-level readback mux.
    // the read data comes directly from the actual modules, with no
    // extra clock between rb_sel and the readback value.
    always @* begin
        case (rb_sel[4:3])
            2'b01: rb_data = dm_rb_data;
            2'b10: rb_data = reg_rb_data;
            2'b11: rb_data = status;
            default: rb_data = 8'h00;
        endcase
    end

    integer raw_spi_writes, accepted_spi_writes;
    integer accepted_stores, accepted_wb, accepted_starts;

    // count at the receiving clk edge, just like the memory modules.
    // counting both raw and accepted spi writes lets us distinguish
    // commands received by the slave from actual changes to dmem.
    always @(posedge clk) begin
        if (!rst_n) begin
            raw_spi_writes = 0;
            accepted_spi_writes = 0;
            accepted_stores = 0;
            accepted_wb = 0;
            accepted_starts = 0;
        end else begin
            if (spi_dmem_we)
                raw_spi_writes = raw_spi_writes + 1;
            if (spi_write_allowed)
                accepted_spi_writes = accepted_spi_writes + 1;
            if (cpu_store_allowed)
                accepted_stores = accepted_stores + 1;
            if (rf_we)
                accepted_wb = accepted_wb + 1;
            if (clear)
                accepted_starts = accepted_starts + 1;
            if (spi_write_allowed && cpu_store_allowed)
                $fatal(1, "Both sources enabled for the DMEM write port");
        end
    end

    task automatic check_byte(input string label_name,
                              input logic [7:0] actual, expected);
        begin
            if (actual !== expected)
                $fatal(1, "%s at %0t: expected %h, got %h",
                       label_name, $time, expected, actual);
        end
    endtask

    task automatic check_mode(input logic expected_run, expected_done,
                              input integer expected_starts);
        begin
            if (running !== expected_run || done !== expected_done ||
                accepted_starts !== expected_starts)
                $fatal(1, "Mode mismatch: running=%b done=%b starts=%0d",
                       running, done, accepted_starts);
        end
    endtask

    task automatic check_dmem_counts(input integer raw, accepted);
        begin
            if (raw_spi_writes !== raw || accepted_spi_writes !== accepted)
                $fatal(1, "DMEM SPI writes: raw=%0d/%0d accepted=%0d/%0d",
                       raw_spi_writes, raw, accepted_spi_writes, accepted);
        end
    endtask

    // spi mode 0 at clk/8. drive during the low phase and sample the
    // returned bit at the rising edge, before the slave shifts again.
    integer half_period = 80;
    task automatic transfer_bit(input logic tx, output logic rx);
        begin
            mosi = tx;
            #(half_period);
            sclk = 1;
            #1;
            rx = miso;
            #(half_period-1);
            sclk = 0;
        end
    endtask

    task automatic transfer_byte(input logic [7:0] tx,
                                 output logic [7:0] rx);
        integer b;
        logic r;
        begin
            for (b = 7; b >= 0; b = b - 1) begin
                transfer_bit(tx[b], r);
                rx[b] = r;
            end
        end
    endtask

    task automatic begin_frame;
        begin
            sclk = 0;
            cs_n = 0;
        end
    endtask

    task automatic end_frame;
        begin
            sclk = 0;
            cs_n = 1;
            mosi = 0;
            #100; // give the synchronized cs_n time to reset framing
        end
    endtask

    // these tasks leave cs_n alone so we can also test a write followed
    // immediately by a read without deselecting the slave.
    task automatic write_frame(input logic [7:0] cmd, data);
        logic [7:0] ignored;
        begin
            transfer_byte(cmd, ignored);
            transfer_byte(data, ignored);
        end
    endtask

    task automatic read_frame(input logic [7:0] cmd, expected);
        logic [7:0] ignored, received;
        begin
            transfer_byte(cmd, ignored);
            transfer_byte(8'h00, received);
            check_byte($sformatf("SPI read cmd %h", cmd), received, expected);
        end
    endtask

    task automatic spi_write(input logic [7:0] cmd, data);
        begin
            begin_frame();
            write_frame(cmd, data);
            end_frame();
        end
    endtask

    task automatic spi_read(input logic [7:0] cmd, expected);
        begin
            begin_frame();
            read_frame(cmd, expected);
            end_frame();
        end
    endtask

    // model one store and one register writeback on the same clock.
    // we're driving the controls that a completed datapath would drive,
    // not claiming that an instruction actually executed.
    task automatic cpu_store_and_wb(input logic [1:0] ma,
                                    input logic [7:0] md,
                                    input logic [1:0] ra,
                                    input logic [7:0] rd);
        begin
            @(negedge clk);
            cpu_store_addr = ma;
            cpu_store_data = md;
            cpu_store_we = 1;
            cpu_wb_addr = ra;
            cpu_wb_data = rd;
            cpu_wb_we = 1;
            @(negedge clk);
            cpu_store_we = 0;
            cpu_wb_we = 0;
        end
    endtask

    task automatic cpu_writeback(input logic [1:0] addr,
                                 input logic [7:0] data);
        begin
            @(negedge clk);
            cpu_wb_addr = addr;
            cpu_wb_data = data;
            cpu_wb_we = 1;
            @(negedge clk);
            cpu_wb_we = 0;
        end
    endtask

    // use the actual load data from memfile. the read is combinational
    // (LW finishes in EX), so the value is ready in the same cycle; it is
    // sampled just after the clock edge, before write back.
    task automatic cpu_load(input logic [1:0] addr,
                            input logic [7:0] expected,
                            output logic [7:0] data);
        begin
            @(negedge clk);
            cpu_load_addr = addr;
            @(posedge clk);
            #1;
            data = cpu_load_data;
            check_byte("CPU load", data, expected);
        end
    endtask

    task automatic finish_program;
        begin
            @(negedge clk);
            end_of_program = 1;
            @(negedge clk);
            end_of_program = 0;
        end
    endtask

    integer n;
    logic [15:0] partial_packet;
    logic ignored_bit;
    logic [7:0] load_value;

    initial begin
        $dumpfile("spi_memory_integration.vcd");
        $dumpvars(0, tb_spi_memory_integration);
        #103;
        rst_n = 1;
        #100;
        check_mode(0, 0, 0);
        spi_read(8'h30, 8'h00);

        // both arrays should be zero after reset. using spi for the
        // checks means the slave has to select and serialize the data.
        for (n = 0; n < 4; n = n + 1) begin
            spi_read(8'h10 + n[7:0], 8'h00);
            spi_read(8'h20 + n[7:0], 8'h00);
        end
        cpu_store_and_wb(0, 8'hFF, 0, 8'hFF); // ignored while in load
        spi_read(8'h10, 8'h00);
        spi_read(8'h20, 8'h00);
        if (accepted_stores != 0 || accepted_wb != 0)
            $fatal(1, "CPU write accepted in LOAD");
        $display("PASS: reset, LOAD status, CPU writes disabled");

        // preload all four dmem slots from the real spi slave.
        spi_write(8'h90, 8'hA5);
        spi_write(8'h91, 8'h3C);
        spi_write(8'h92, 8'h81);
        spi_write(8'h93, 8'h7E);
        spi_read(8'h10, 8'hA5);
        spi_read(8'h11, 8'h3C);
        spi_read(8'h12, 8'h81);
        spi_read(8'h13, 8'h7E);
        check_dmem_counts(4, 4);

        // index bit 2 is ignored at the memory port, so alias index 4
        // should change slot 0. also try a read right after an spi write
        // while keeping cs_n low, since we have no readback register.
        spi_write(8'h94, 8'h96);
        spi_read(8'h14, 8'h96);
        begin_frame();
        write_frame(8'h91, 8'hD2);
        read_frame(8'h11, 8'hD2);
        read_frame(8'h10, 8'h96);
        end_frame();
        check_dmem_counts(6, 6);
        $display("PASS: real DMEM preload/readback, aliasing and back-to-back transfers");

        // only 15 bits of the 16-bit write: the real dmem must not change.
        partial_packet = 16'h92FF;
        begin_frame();
        for (n = 15; n >= 1; n = n - 1)
            transfer_bit(partial_packet[n], ignored_bit);
        end_frame();
        check_dmem_counts(6, 6);
        spi_read(8'h12, 8'h81);

        // the spi protocol reserves register writes. a nonzero value
        // sent to this command should not overwrite a real register.
        spi_write(8'hA2, 8'hFF);
        spi_read(8'h22, 8'h00);
        $display("PASS: aborted DMEM write and reserved register write");

        // start bit must be 1 to enter run. start during run shouldn't
        // clear the cpu again, even though spi still generates its pulse.
        spi_write(8'hB0, 8'hFE);
        check_mode(0, 0, 0);
        spi_read(8'h30, 8'h00);
        spi_write(8'hB0, 8'h01);
        check_mode(1, 0, 1);
        spi_read(8'h30, 8'h01);

        spi_write(8'h90, 8'hFF); // decoded but blocked by running
        check_dmem_counts(7, 6);  // dmem[0] still 0x96 --> read back after DONE
        spi_write(8'hB0, 8'h01);
        check_mode(1, 0, 1);
        $display("PASS: START, RUN status, SPI DMEM write blocked in RUN");

        // simulate cpu updates while running. the spi master can only
        // read them back after DONE, when the read ports go back to spi.
        cpu_store_and_wb(2, 8'hD6, 1, 8'hC7);

        // read the newly stored byte using the cpu load port,
        // then feed that exact value into the register writeback port.
        cpu_load(2, 8'hD6, load_value);
        cpu_writeback(3, load_value);

        cpu_store_and_wb(3, 8'h68, 0, 8'h12);
        cpu_writeback(2, 8'hF0);

        if (accepted_stores != 2 || accepted_wb != 4)
            $fatal(1, "Unexpected number of CPU writes");

        // manually raise end_of_program since the datapath isn't in
        // this test yet. verify the real mode controller's done state.
        finish_program();
        check_mode(0, 1, 1);
        spi_read(8'h30, 8'h02);

        // read ports are back on spi --> check the cpu's updates and the blocked write
        spi_read(8'h10, 8'h96);
        spi_read(8'h12, 8'hD6);
        spi_read(8'h13, 8'h68);
        spi_read(8'h20, 8'h12);
        spi_read(8'h21, 8'hC7);
        spi_read(8'h22, 8'hF0);
        spi_read(8'h23, 8'hD6);
        spi_read(8'h24, 8'h12); // register address alias of r0
        $display("PASS: CPU store/load/writeback with real SPI readback");
        cpu_store_and_wb(2, 8'hFF, 2, 8'hFF);
        if (accepted_stores != 2 || accepted_wb != 4)
            $fatal(1, "CPU write accepted in DONE");
        spi_read(8'h12, 8'hD6);
        spi_read(8'h22, 8'hF0);

        // spi can edit dmem again after done, and a new start should
        // keep the contents of both storage modules intact.
        spi_write(8'h93, 8'hB6);
        check_dmem_counts(8, 7);
        spi_read(8'h13, 8'hB6);
        spi_write(8'hB0, 8'h01);
        check_mode(1, 0, 2);
        spi_read(8'h30, 8'h01);
        finish_program();
        check_mode(0, 1, 2);
        spi_read(8'h30, 8'h02);
        spi_read(8'h10, 8'h96);
        spi_read(8'h11, 8'hD2);
        spi_read(8'h12, 8'hD6);
        spi_read(8'h13, 8'hB6);
        spi_read(8'h20, 8'h12);
        spi_read(8'h21, 8'hC7);
        spi_read(8'h22, 8'hF0);
        spi_read(8'h23, 8'hD6);
        $display("PASS: DONE, reload and restart with storage preserved");

        // start again so reset below hits while running
        spi_write(8'hB0, 8'h01);
        check_mode(1, 0, 3);

        // reset after data has been written and run is active.
        rst_n = 0;
        #100;
        rst_n = 1;
        #100;
        check_mode(0, 0, 0);
        check_dmem_counts(0, 0);
        spi_read(8'h30, 8'h00);
        for (n = 0; n < 4; n = n + 1) begin
            spi_read(8'h10 + n[7:0], 8'h00);
            spi_read(8'h20 + n[7:0], 8'h00);
        end
        $display("PASS: reset clears real memories and mode");

        $display("PASS: all SPI/memory integration harness checks completed");
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "Testbench timeout");
    end
endmodule
