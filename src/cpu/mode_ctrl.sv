// mode control --> LOAD / RUN / DONE for the CPU, driven by the SPI START bit
// states are just the two flops: LOAD (running 0, done 0), RUN (1, 0), DONE (0, 1)
// START is ignored while running, START in LOAD or DONE begins a new run
module mode_ctrl (
    input logic clk,
    input logic rst_n,
    input logic start_pulse,      // from spi_slave --> master wrote 1 to bit 0 of 0xB0 (one cycle)
    input logic end_of_program,   // from datapath --> slot 3 retired in WB without a taken jump
    output logic clear,           // to PC, flags, valid bits --> reset them for a new run
    output logic running,         // CPU is executing --> gates every PC / pipeline / write update
    output logic done             // last program finished --> status bit for the master to poll
);

    // clear only works when not running, so START mid-program is ignored
    assign clear = start_pulse && !running;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running <= 1'b0;
            done <= 1'b0;
        end
        else if (clear) begin
            // LOAD or DONE --> RUN transition
            running <= 1'b1;
            done <= 1'b0;
        end
        else if (running && end_of_program) begin
            // RUN --> DONE transition
            running <= 1'b0;
            done <= 1'b1;
        end
    end

endmodule