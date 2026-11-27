`timescale 1ns/1ps
// Port-only board testbench. It touches nothing but clk100 and led, so the same
// file checks the RTL, the post-synthesis netlist and the post-route timing
// netlist (Vivado project simulation modes). PASS requires LD0 (clock locked)
// and LD1 (all 16 stored cases matched) on, and LD2 (failure) off.
module tb_board_netlist;
    logic clk100 = 0;
    always #5 clk100 = !clk100;     // 100 MHz board oscillator
    wire [7:0] led;
    zedboard_selftest dut (.clk100(clk100), .led(led));

    initial begin
        $timeformat(-6, 2, " us", 10);   // print simulation times in microseconds
        $display("Board netlist test started: waiting for LD1 (pass) or LD2 (fail).");
        fork
            wait (led[1] === 1'b1 || led[2] === 1'b1);
            #2_000_000;               // 2 ms simulated-time limit
        join_any
        disable fork;
        #1000;
        if (led[0] !== 1'b1 || led[1] !== 1'b1 || led[2] !== 1'b0)
            $fatal(1, "FAIL: led=%b at %t (LD0 locked, LD1 pass, LD2 fail)", led, $realtime);
        $display("PASS: board self-test complete, led=%b at %t", led, $realtime);
        $finish;
    end
endmodule
