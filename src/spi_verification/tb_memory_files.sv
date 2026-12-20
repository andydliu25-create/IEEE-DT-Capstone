`timescale 1ns/1ps

// test the real regfile and memfile modules without the datapath.
// this way we can check their read/write timing separately from forwarding,
// stalls, and the spi controller (those will need their own tests).
module tb_memory_files;
    logic clk = 0;
    always #10 clk = ~clk; // 20 ns period, same 50 mhz clk as the cpu

    logic rst_n = 1;

    // register file ports
    logic rf_we = 0;
    logic [1:0] rf_waddr = 0;
    logic [7:0] rf_wdata = 0;
    logic [1:0] rf_ra = 0, rf_rbp = 0, rf_rbidx = 0;
    wire [7:0] rf_a, rf_b, rf_rbdata;

    // data memory ports
    logic dm_we = 0;
    logic [1:0] dm_waddr = 0;
    logic [7:0] dm_wdata = 0;
    logic [1:0] dm_raddr = 0, dm_rbidx = 0;
    wire [7:0] dm_rdata, dm_rbdata;

    regFile dut_reg (
        .clk(clk), .rst_n(rst_n),
        .wEnable(rf_we), .wAddr(rf_waddr), .wData(rf_wdata),
        .rAddr1(rf_ra), .rData1(rf_a),
        .rAddr2(rf_rbp), .rData2(rf_b),
        .rbIdx(rf_rbidx), .rbData(rf_rbdata)
    );

    memFile dut_mem (
        .clk(clk), .rst_n(rst_n),
        .wEnable(dm_we), .wAddr(dm_waddr), .wData(dm_wdata),
        .rAddr(dm_raddr), .rData(dm_rdata),
        .rbIdx(dm_rbidx), .rbData(dm_rbdata)
    );

    // our expected values live here, not inside either dut. update them
    // based on the inputs we're sending and compare all five output ports.
    logic [7:0] expected_reg [0:3];
    logic [7:0] expected_mem [0:3];
    logic [7:0] expected_load;
    integer cycle_no = 0;

    task automatic check_byte(input string port_name,
                              input logic [7:0] actual, expected);
        begin
            // use !== so an unknown x/z value fails the test too.
            if (actual !== expected)
                $fatal(1, "cycle %0d at %0t: %s expected %h got %h",
                       cycle_no, $time, port_name, expected, actual);
        end
    endtask

    task automatic check_outputs(input string phase);
        begin
            check_byte({phase, " reg rData1"}, rf_a, expected_reg[rf_ra]);
            check_byte({phase, " reg rData2"}, rf_b, expected_reg[rf_rbp]);
            check_byte({phase, " reg rbData"}, rf_rbdata, expected_reg[rf_rbidx]);
            check_byte({phase, " mem rData"}, dm_rdata, expected_load);
            check_byte({phase, " mem rbData"}, dm_rbdata, expected_mem[dm_rbidx]);
        end
    endtask

    // check a full system clock cycle. the register reads and both spi
    // readback ports are combinational, while the normal dmem read is
    // combinational too (3-stage pipeline, LW reads in EX), but writes land
    // on the rising edge, so we still check both sides of the clk edge.
    task automatic step_cycle(
        input logic rwe,
        input logic [1:0] rwa,
        input logic [7:0] rwd,
        input logic [1:0] ra, rb, rback,
        input logic mwe,
        input logic [1:0] mwa,
        input logic [7:0] mwd,
        input logic [1:0] mra, mback
    );
        begin
            @(negedge clk);
            cycle_no = cycle_no + 1;

            // drive on the falling edge so the dut has half a clk period
            // before sampling writes on the rising edge.
            rf_we = rwe;
            rf_waddr = rwa;
            rf_wdata = rwd;
            rf_ra = ra;
            rf_rbp = rb;
            rf_rbidx = rback;
            dm_we = mwe;
            dm_waddr = mwa;
            dm_wdata = mwd;
            dm_raddr = mra;
            dm_rbidx = mback;

            // the dmem load read is combinational --> it shows the
            // current contents of the selected slot right away.
            expected_load = expected_mem[mra];

            #1; // give combinational outputs time to settle
            check_outputs("before posedge");

            // a simultaneous read/write to the same dmem slot: rdata and
            // rbdata both show the old value before the edge and the new
            // value after it.
            @(posedge clk);
            if (rwe)
                expected_reg[rwa] = rwd;
            if (mwe)
                expected_mem[mwa] = mwd;
            expected_load = expected_mem[mra];

            #1; // nonblocking assignments in the dut have now taken effect
            check_outputs("after posedge");
        end
    endtask

    // reset in the middle of a low clk phase, not on a posedge. if a
    // module accidentally uses synchronous reset we'd catch it here.
    // also leave write enables high while reset is asserted so we can
    // check that reset wins over a write.
    task automatic reset_and_check;
        integer idx;
        begin
            @(negedge clk);
            #2;
            rf_we = 1;
            rf_waddr = 2'b10;
            rf_wdata = 8'hFF;
            dm_we = 1;
            dm_waddr = 2'b10;
            dm_wdata = 8'hFF;
            rst_n = 0;

            expected_load = 0;
            for (idx = 0; idx < 4; idx = idx + 1) begin
                expected_reg[idx] = 0;
                expected_mem[idx] = 0;
            end

            // all these checks finish before the next rising edge.
            for (idx = 0; idx < 4; idx = idx + 1) begin
                rf_ra = idx[1:0];
                rf_rbp = idx[1:0];
                rf_rbidx = idx[1:0];
                dm_rbidx = idx[1:0];
                #1;
                check_outputs("async reset");
            end

            // still in reset at this edge, so the enabled writes
            // to slot 2 must not get through either.
            @(posedge clk);
            #1;
            for (idx = 0; idx < 4; idx = idx + 1) begin
                rf_ra = idx[1:0];
                rf_rbp = idx[1:0];
                rf_rbidx = idx[1:0];
                dm_rbidx = idx[1:0];
                #1;
                check_outputs("reset with writes enabled");
            end

            @(negedge clk);
            rf_we = 0;
            dm_we = 0;
            #2;
            rst_n = 1;
            @(posedge clk);
            #1;
            check_outputs("reset released");
        end
    endtask

    integer a, b, c, n;
    initial begin
        $dumpfile("memory_files.vcd");
        $dumpvars(0, tb_memory_files);

        reset_and_check();
        $display("PASS: asynchronous reset and reset priority");

        // fill all four locations with different values. r0 is writable
        // in this isa, so don't treat it like the zero register in risc-v.
        // each call has inputs for regfile first, then memfile.
        step_cycle(1, 0, 8'hA5, 0, 1, 0, 1, 0, 8'h11, 0, 0);
        step_cycle(1, 1, 8'h3C, 0, 1, 1, 1, 1, 8'h22, 1, 1);
        step_cycle(1, 2, 8'h81, 2, 0, 2, 1, 2, 8'h33, 2, 2);
        step_cycle(1, 3, 8'h7E, 3, 2, 3, 1, 3, 8'h44, 3, 3);

        // try every combination of the two operand addresses and the
        // independent readback address. also vary the dmem read and
        // readback address. we change write data too, but writes are off.
        // nothing in either array should change just from reading it.
        for (a = 0; a < 4; a = a + 1) begin
            for (b = 0; b < 4; b = b + 1) begin
                for (c = 0; c < 4; c = c + 1) begin
                    step_cycle(0, b[1:0], 8'hFF,
                               a[1:0], b[1:0], c[1:0],
                               0, b[1:0], 8'hFF, a[1:0], c[1:0]);
                end
            end
        end
        $display("PASS: all addresses, independent read ports, write disabled");

        // explicitly read the same slot we're writing to. for the
        // register file, raw read ports see the old value before clk
        // and the new value after clk (forwarding is outside this module).
        // dmem works the same way: both the load read and the readback
        // see the old value before clk and the new value after clk.
        step_cycle(1, 2, 8'hC7, 2, 2, 2, 1, 2, 8'hD6, 2, 2);
        step_cycle(0, 2, 8'h00, 2, 2, 2, 0, 2, 8'h00, 2, 2);
        $display("PASS: same-address read/write behavior");

        // store to one address while loading a different address,
        // then load what we just stored on the following clock.
        // this also checks that writes don't block the load read.
        step_cycle(1, 0, 8'h56, 0, 3, 3, 1, 0, 8'h92, 1, 0);
        step_cycle(0, 0, 8'h00, 0, 3, 0, 0, 0, 8'h00, 0, 1);
        $display("PASS: concurrent read/write and store followed by load");

        // exercise every possible 8-bit value in both memories.
        // cycle through the four addresses instead of using only slot 0.
        // read the actual contents back on the same and following cycles.
        for (n = 0; n < 256; n = n + 1) begin
            step_cycle(1, n[1:0], n[7:0],
                       n[1:0], ~n[1:0], n[1:0],
                       1, n[1:0], ~n[7:0], n[1:0], n[1:0]);
            step_cycle(0, n[1:0], 8'h00,
                       n[1:0], ~n[1:0], n[1:0],
                       0, n[1:0], 8'h00, n[1:0], n[1:0]);
        end
        $display("PASS: all 256 data values in both modules");

        // reset again after the arrays have been populated, so we know
        // the reset actually clears stored data and the dmem read output.
        // select slot 2 before reset, so the dmem load read is
        // nonzero as well (slot 2 ended up storing 0x01 in the sweep).
        step_cycle(0, 0, 8'h00, 2, 1, 3, 0, 0, 8'h00, 2, 3);
        reset_and_check();
        $display("PASS: reset after memory and register writes");

        $display("PASS: all standalone memory/register checks (%0d cycles)", cycle_no);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Testbench timeout");
    end
endmodule
