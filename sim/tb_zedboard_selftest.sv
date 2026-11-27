`timescale 1ns/1ps
// Behavioral substitute ONLY for simulation. Never add this file to synthesis.
module hybrid_clock (
    input wire clk_in1, reset,
    output logic clk_out1 = 0,
    output logic locked = 0
);
    integer count = 0;
    always @(posedge clk_in1) begin
        if (reset) begin clk_out1 <= 0; count <= 0; locked <= 0; end
        else begin
            clk_out1 <= !clk_out1;
            if (count < 10) count <= count + 1;
            else locked <= 1;
        end
    end
endmodule

module tb_zedboard_selftest #(
    parameter int ROWS_PER_CYCLE = 1
);
    logic clk100 = 0;
    always #5 clk100 = !clk100;
    wire [7:0] led;
    zedboard_selftest #(.ROWS_PER_CYCLE(ROWS_PER_CYCLE)) dut (.*);
    integer cycles = 0;
    integer fd;
    always @(posedge dut.clk50) begin
        cycles = cycles + 1;
        if (led[2]) $fatal(1, "Board self-test comparison failed");
        if (cycles > 200000) $fatal(1, "Board wrapper timed out");
    end
    initial begin
        wait (led[1]);
        repeat (20) @(negedge dut.clk50);
        if (!led[0] || led[2] || dut.received != 16 || dut.sent != 16)
            $fatal(1, "Board wrapper completion/status mismatch");
        fd = $fopen("reports/board_wrapper_results.json", "w");
        if (!fd) $fatal(1, "Create reports directory before simulation");
        $fdisplay(fd, "{");
        $fdisplay(fd, "  \"status\": \"PASS\",");
        $fdisplay(fd, "  \"cases\": 16,");
        $fdisplay(fd, "  \"cycles\": %0d,", cycles);
        $fdisplay(fd, "  \"scope\": \"RTL wrapper with behavioral clock stub\",");
        $fdisplay(fd, "  \"physical_hardware_test\": false");
        $fdisplay(fd, "}");
        $fclose(fd);
        $display("PASS: board wrapper completed 16 cases in %0d cycles", cycles);
        $finish;
    end
endmodule
