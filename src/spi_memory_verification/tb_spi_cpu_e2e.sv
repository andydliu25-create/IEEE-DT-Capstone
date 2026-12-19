`timescale 1ns/1ps

// run the six directed programs from the spi e2e test plan.
// all program loading and result checking goes through the spi pins.
// we're not writing to internal memories or forcing the cpu to finish.
module tb_spi_cpu_e2e;
    logic clk = 0;
    always #10 clk = ~clk; // 50 mhz, same as the earlier verification benches

    logic rst_n = 1;
    logic sclk = 0, cs_n = 1, mosi = 0;
    wire miso;

    spi_cpu_e2e_adapter dut (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .cs_n(cs_n), .mosi(mosi), .miso(miso)
    );

    localparam integer HALF_PERIOD = 80;
    localparam integer MAX_POLLS = 32;
    integer tests_passed = 0;

    // spi mode 0, msb first. the cpu clock is eight times faster than
    // sclk, giving the slave enough time to synchronize each edge.
    // sample just after the master's rising edge, before the slave's
    // synchronized edge reaches its shift register.
    task automatic transfer_byte(input logic [7:0] tx,
                                 output logic [7:0] rx);
        integer bit_idx;
        begin
            for (bit_idx = 7; bit_idx >= 0; bit_idx = bit_idx - 1) begin
                mosi = tx[bit_idx];
                #(HALF_PERIOD);
                sclk = 1;
                #1;
                rx[bit_idx] = miso;
                #(HALF_PERIOD - 1);
                sclk = 0;
            end
        end
    endtask

    // keep cs_n low for both bytes, then give the synchronized
    // chip select enough time to reset the slave's framing.
    // for reads, only the received second byte is meaningful.
    task automatic spi_transaction(input logic [7:0] cmd, data,
                                    output logic [7:0] received);
        logic [7:0] ignored;
        begin
            sclk = 0;
            cs_n = 0;
            transfer_byte(cmd, ignored);
            transfer_byte(data, received);
            cs_n = 1;
            mosi = 0;
            #100;
        end
    endtask

    task automatic spi_write(input logic [7:0] cmd, data);
        logic [7:0] ignored;
        begin
            spi_transaction(cmd, data, ignored);
        end
    endtask

    task automatic spi_read(input logic [7:0] cmd,
                            output logic [7:0] received);
        begin
            spi_transaction(cmd, 8'h00, received);
        end
    endtask

    // use case inequality so an x or z on miso counts as a failure
    // instead of being ignored by an ordinary inequality comparison.
    task automatic expect_read(input string test_name,
                               input logic [7:0] cmd, expected);
        logic [7:0] actual;
        begin
            spi_read(cmd, actual);
            if (actual !== expected)
                $fatal(1, "%s: SPI cmd %02h expected %02h, got %02h at %0t",
                       test_name, cmd, expected, actual, $time);
        end
    endtask

    // reset between independent programs so old register values don't
    // affect the next test. start is deliberately separate from reset.
    task automatic reset_cpu;
        begin
            sclk = 0;
            cs_n = 1;
            mosi = 0;
            @(negedge clk);
            #3;
            rst_n = 0;
            #100;
            rst_n = 1;
            #100;
        end
    endtask

    // the leftmost byte belongs to imem slot 0, then slots 1, 2 and 3.
    // write every slot even for short programs so there is no ambiguity
    // about what gets executed in the unused slots.
    task automatic load_program(input logic [31:0] program_bytes);
        integer i;
        logic [7:0] cmd;
        begin
            for (i = 0; i < 4; i = i + 1) begin
                cmd = 8'h80 + i;
                spi_write(cmd, program_bytes[31 - 8*i -: 8]);
            end
        end
    endtask

    // checking all four locations matters because an incorrect address
    // decode might modify a different register or memory location.
    // bank order is the same as the packed program above (0 to 3).
    task automatic check_bank(input string test_name,
                              input logic [7:0] base_cmd,
                              input logic [31:0] expected_bank);
        integer i;
        logic [7:0] cmd;
        begin
            for (i = 0; i < 4; i = i + 1) begin
                cmd = base_cmd + i;
                expect_read(test_name, cmd, expected_bank[31 - 8*i -: 8]);
            end
        end
    endtask

    task automatic preload_dmem(input logic [31:0] initial_dmem);
        integer i;
        logic [7:0] cmd;
        begin
            for (i = 0; i < 4; i = i + 1) begin
                cmd = 8'h90 + i;
                // reset has already cleared dmem, so only send actual
                // preloads here (we check all four locations afterwards).
                if (initial_dmem[31 - 8*i -: 8] != 8'h00)
                    spi_write(cmd, initial_dmem[31 - 8*i -: 8]);
            end
        end
    endtask

    task automatic wait_for_done(input string test_name,
                                 input logic [7:0] expected_status);
        integer polls;
        logic [7:0] status_byte;
        begin
            polls = 0;
            status_byte = 8'h00;

            // a four-instruction program can finish before an spi
            // transaction completes, so we don't require seeing run.
            // poll done instead, with a limit in case the cpu gets stuck.
            while (polls < MAX_POLLS && status_byte[1:0] !== 2'b10) begin
                spi_read(8'h30, status_byte);
                polls = polls + 1;
                if ((^status_byte) === 1'bx)
                    $fatal(1, "%s: unknown SPI status %02h", test_name, status_byte);
                if (status_byte[1:0] === 2'b11)
                    $fatal(1, "%s: running and done both set", test_name);
            end

            if (status_byte[1:0] !== 2'b10)
                $fatal(1, "%s: timeout after %0d status polls (last status %02h)",
                       test_name, polls, status_byte);

            // check the full planned status byte, including the final pc
            // and comparison flags, not just whether execution stopped.
            if (status_byte !== expected_status)
                $fatal(1, "%s: final status expected %02h, got %02h",
                       test_name, expected_status, status_byte);
        end
    endtask

    task automatic run_case(input string test_name,
                            input logic [31:0] program_bytes,
                            input logic [31:0] initial_dmem,
                            input logic [31:0] expected_regs,
                            input logic [31:0] expected_dmem,
                            input logic [7:0] expected_status);
        begin
            $display("\n--- %s ---", test_name);
            reset_cpu();

            // check the reset state through miso, before loading a program.
            expect_read(test_name, 8'h30, 8'h00);
            check_bank(test_name, 8'h20, 32'h00000000);
            check_bank(test_name, 8'h10, 32'h00000000);

            preload_dmem(initial_dmem);
            check_bank(test_name, 8'h10, initial_dmem);
            load_program(program_bytes);

            // the real spi slave generates start_pulse, and the real mode
            // controller waits for the actual cpu's end_of_program signal.
            spi_write(8'hB0, 8'h01);
            wait_for_done(test_name, expected_status);

            // all the architectural checks here use external spi reads.
            check_bank(test_name, 8'h20, expected_regs);
            check_bank(test_name, 8'h10, expected_dmem);
            expect_read(test_name, 8'h30, expected_status);

            tests_passed = tests_passed + 1;
            $display("PASS: %s", test_name);
        end
    endtask

    initial begin
        $dumpfile("spi_cpu_e2e.vcd");
        $dumpvars(0, tb_spi_cpu_e2e);

        // nop x4: no architectural changes, but slot 3 must still retire.
        run_case("NOP and program completion",
                 32'h83838383, 32'h00000000,
                 32'h00000000, 32'h00000000, 8'h62);

        // addi r0,3; addi r0,1; add r1,r0; add r1,r1.
        // the last add reads r1 twice, both operands must see its new value.
        run_case("Arithmetic forwarding",
                 32'h93911415, 32'h00000000,
                 32'h04080000, 32'h00000000, 8'h62);

        // addi r0,3; addi r1,2; xor r0,r1; or r1,r0.
        run_case("Logical operations",
                 32'h93965144, 32'h00000000,
                 32'h01030000, 32'h00000000, 8'h62);

        // lw r1,r0; addi r1,1; addi r2,2; sw r1,r2.
        // dmem[0] starts at a5, the dependent add makes a6, and the
        // store should put a6 in dmem[2] without changing dmem[0].
        run_case("Load-use hazard and store",
                 32'hE4959AF6, 32'hA5000000,
                 32'h00A60200, 32'hA500A600, 8'h62);

        // cmp r0,r0; je +1; addi r3,3; addi r2,1.
        // slot 2 must be flushed. if it gets through, r3 will become 3.
        run_case("Taken branch and flush",
                 32'h00619F99, 32'h00000000,
                 32'h00000100, 32'h00000000, 8'h6A);

        // subi r0,1; cmp r0,r1; je +1; addi r1,1.
        // ff is -1 in an 8-bit signed comparison, so lt=1 and eq=0.
        // the je must fall through to slot 3 instead of jumping to slot 0.
        run_case("Signed comparison and untaken branch",
                 32'hA1016195, 32'h00000000,
                 32'hFF010000, 32'h00000000, 8'h72);

        if (tests_passed != 6)
            $fatal(1, "Expected 6 completed programs, got %0d", tests_passed);
        $display("\nPASS: all 6 end-to-end SPI CPU program checks completed");
        $finish;
    end

    // safety net for a simulation that gets stuck for any other reason
    // (5 ms is much longer than these six tests need at this spi rate).
    initial begin
        #5000000;
        $fatal(1, "End-to-end SPI testbench watchdog expired");
    end
endmodule

// temporary test-only wiring for the cpu, mode controller and spi slave.
// the production tinytapeout wrapper is still being developed, so this
// gives the bench a stable four-pin spi interface in the meantime.
// once that wrapper is ready, we can test it instead of this adapter.
// there is no behavioral cpu or memory model here; every operation
// is performed by the actual rtl instantiated below.
module spi_cpu_e2e_adapter (
    input  logic clk, rst_n,
    input  logic sclk, cs_n, mosi,
    output wire miso
);
    wire [7:0] rb_data, core_rb_data, wr_data;
    wire [4:0] rb_sel;
    wire [2:0] wr_addr;
    wire imem_we, dmem_we, start_pulse;
    wire running, done, clear, end_of_program;
    wire [1:0] pc;
    wire eq, lt;

    spi_slave spi (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .cs_n(cs_n), .mosi(mosi), .miso(miso),
        .rb_data(rb_data), .rb_sel(rb_sel),
        .wr_addr(wr_addr), .wr_data(wr_data),
        .imem_we(imem_we), .dmem_we(dmem_we),
        .start_pulse(start_pulse)
    );

    mode_ctrl ctrl (
        .clk(clk), .rst_n(rst_n),
        .start_pulse(start_pulse), .end_of_program(end_of_program),
        .clear(clear), .running(running), .done(done)
    );

    cpuTop cpu (
        .clk(clk), .rst_n(rst_n),
        .running(running), .clear(clear),
        .imem_we(imem_we), .dmem_we(dmem_we),
        .wr_addr(wr_addr), .wr_data(wr_data),
        .rb_sel(rb_sel), .core_rb_data(core_rb_data),
        .end_of_program(end_of_program), .pc(pc), .eq(eq), .lt(lt)
    );

    // cpuTop handles register and dmem readback. the system region
    // selects the status byte as described in the team design document.
    wire [7:0] status = {1'b0, pc, lt, eq, 1'b0, done, running};
    assign rb_data = (rb_sel[4:3] == 2'b11) ? status : core_rb_data;
endmodule
