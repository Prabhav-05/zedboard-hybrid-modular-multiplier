`timescale 1ns/1ps
`include "generated/vector_count.svh"
module tb_hybrid_modmul #(
    parameter int ROWS_PER_CYCLE = 1
);
    import hybrid_constants_pkg::*;
    // Long output stall: starts before the first result can appear, so the
    // pipeline fills and backpressure reaches the input.
    localparam int STALL_START = 40, STALL_END = 3000, WARMUP_CHECK = 2000;
    logic clk = 0;
    always #10 clk = ~clk; // 50 MHz
    logic reset = 1, in_valid = 0, out_ready = 0;
    wire in_ready, out_valid;
    logic [1023:0] x = 0, y = 0;
    wire [1023:0] result;
    hybrid_modmul_1024 #(.ROWS_PER_CYCLE(ROWS_PER_CYCLE)) dut (.*);

    logic [1023:0] vx [0:`VECTOR_COUNT-1], vy [0:`VECTOR_COUNT-1];
    logic [1023:0] expected [0:`VECTOR_COUNT-1];
    logic [2047:0] products [0:`VECTOR_COUNT-1];
    logic [2047:0] f1 [0:`VECTOR_COUNT-1], f2 [0:`VECTOR_COUNT-1], f3 [0:`VECTOR_COUNT-1];
    logic [1031:0] coarse [0:`VECTOR_COUNT-1];
    integer acceptance_cycle [0:`VECTOR_COUNT-1];
    integer cycles = 0, sent = 0, received = 0, product_count = 0, folded_count = 0;
    integer fold_count [0:2];
    integer coarse_count = 0, first_branch = 0, second_branch = 0;
    integer overlap_ab = 0, overlap_abc = 0, output_stalls = 0, input_stalls = 0;
    integer busy_a = 0, busy_b = 0, busy_c = 0;   // cycles each stage spends computing
    integer limit = 3, requested_cases = `VECTOR_COUNT;
    integer previous_accept = -1, min_input_interval = 32'h7fffffff;
    integer previous_output = -1, min_output_interval = 32'h7fffffff;
    integer max_latency = 0, first_valid_latency = -1, fd;
    logic accepted_last = 0, checking = 0, was_stalled = 0;
    logic [1023:0] stalled_result;

    // The source holds valid and both operands until an actual acceptance.
    always @(negedge clk) begin
        if (reset) begin in_valid = 0; out_ready = 0; end
        else begin
            if (!in_valid || accepted_last) begin
                in_valid = (sent < limit) && (cycles % 17 != 0);
                if (sent < limit) begin x = vx[sent]; y = vy[sent]; end
            end
            // A long stall fills all three stages and propagates backpressure.
            out_ready = !((cycles >= STALL_START && cycles < STALL_END) || (cycles % 97 < 7));
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            cycles = 0; sent = 0; received = 0; product_count = 0; folded_count = 0;
            coarse_count = 0; first_branch = 0; second_branch = 0;
            overlap_ab = 0; overlap_abc = 0; output_stalls = 0; input_stalls = 0;
            busy_a = 0; busy_b = 0; busy_c = 0;
            fold_count[0] = 0; fold_count[1] = 0; fold_count[2] = 0;
            previous_accept = -1; previous_output = -1;
            min_input_interval = 32'h7fffffff; min_output_interval = 32'h7fffffff;
            max_latency = 0; first_valid_latency = -1;
            accepted_last = 0; was_stalled = 0;
        end else begin
            cycles = cycles + 1;
            accepted_last = in_valid && in_ready;
            if (accepted_last) begin
                if (sent >= limit) $fatal(1, "Unexpected extra input acceptance");
                acceptance_cycle[sent] = cycles;
                if (previous_accept >= 0 && cycles-previous_accept < min_input_interval)
                    min_input_interval = cycles-previous_accept;
                previous_accept = cycles;
                sent = sent + 1;
            end
            if (was_stalled && (!out_valid || result !== stalled_result))
                $fatal(1, "Output changed during backpressure");
            was_stalled = out_valid && !out_ready;
            stalled_result = result;

            if (checking) begin
                if (in_valid && !in_ready) input_stalls = input_stalls + 1;
                if (out_valid && !out_ready) output_stalls = output_stalls + 1;
                if (dut.stage_a_active) busy_a = busy_a + 1;
                if (dut.stage_b_active) busy_b = busy_b + 1;
                if (dut.stage_c_active) busy_c = busy_c + 1;
                if (dut.stage_a_active && dut.stage_b_active) overlap_ab = overlap_ab + 1;
                if (dut.stage_a_active && dut.stage_b_active && dut.stage_c_active)
                    overlap_abc = overlap_abc + 1;
                if (dut.a_valid && dut.a_ready) begin
                    if (product_count >= limit || dut.product !== products[product_count])
                        $fatal(1, "Product mismatch at transaction %0d", product_count);
                    product_count = product_count + 1;
                end
                if (dut.fold_done) begin
                    case (dut.fold_number)
                        0: if (dut.fold_value !== f1[fold_count[0]])
                            $fatal(1, "Fold 1 mismatch at %0d", fold_count[0]);
                        1: if (dut.fold_value !== f2[fold_count[1]])
                            $fatal(1, "Fold 2 mismatch at %0d", fold_count[1]);
                        2: if (dut.fold_value !== f3[fold_count[2]])
                            $fatal(1, "Fold 3 mismatch at %0d", fold_count[2]);
                        default: $fatal(1, "Invalid fold number");
                    endcase
                    fold_count[dut.fold_number] = fold_count[dut.fold_number] + 1;
                end
                if (dut.b_valid && dut.b_ready) begin
                    if (folded_count >= limit || dut.folded !== f3[folded_count][1153:0])
                        $fatal(1, "Fold-stage transfer mismatch at %0d", folded_count);
                    folded_count = folded_count + 1;
                end
                if (dut.coarse_done) begin
                    if (coarse_count >= limit || {2'b0, dut.coarse_value} !== coarse[coarse_count])
                        $fatal(1, "Coarse reduction mismatch at %0d", coarse_count);
                    if (dut.stage_c.accumulator[1039:1030] !== 0)
                        $fatal(1, "Coarse reduction overflow");
                    coarse_count = coarse_count + 1;
                end
                if (out_valid && first_valid_latency < 0)
                    first_valid_latency = cycles - acceptance_cycle[0];
                if (out_valid && out_ready) begin
                    if (received >= limit || result !== expected[received])
                        $fatal(1, "Result mismatch at transaction %0d", received);
                    if (result >= MODULUS) $fatal(1, "Noncanonical result");
                    if (dut.selected_second) second_branch = second_branch + 1;
                    else first_branch = first_branch + 1;
                    if (cycles-acceptance_cycle[received] > max_latency)
                        max_latency = cycles-acceptance_cycle[received];
                    if (previous_output >= 0 && cycles-previous_output < min_output_interval)
                        min_output_interval = cycles-previous_output;
                    previous_output = cycles;
                    received = received + 1;
                    if (received % 100 == 0) begin
                        $display("Verified %0d/%0d at cycle %0d", received, limit, cycles);
                        $fflush();
                    end
                end
                if (cycles > limit*20000 + 200000) $fatal(1, "Transaction timeout");
            end
        end
    end

    task automatic require_file(input string path);
        integer handle;
        begin
            handle = $fopen(path, "r");
            if (!handle) $fatal(1, "Missing simulation input: %s. Check the generated folder in the simulation run directory.", path);
            $fclose(handle);
        end
    endtask

    initial begin
        require_file("generated/residue_rom.mem");
        require_file("generated/correction_rom.mem");
        require_file("generated/vectors_x.mem");
        require_file("generated/vectors_y.mem");
        require_file("generated/vectors_product.mem");
        require_file("generated/vectors_fold1.mem");
        require_file("generated/vectors_fold2.mem");
        require_file("generated/vectors_fold3.mem");
        require_file("generated/vectors_coarse.mem");
        require_file("generated/vectors_result.mem");
        $readmemh("generated/vectors_x.mem", vx);
        $readmemh("generated/vectors_y.mem", vy);
        $readmemh("generated/vectors_product.mem", products);
        $readmemh("generated/vectors_fold1.mem", f1);
        $readmemh("generated/vectors_fold2.mem", f2);
        $readmemh("generated/vectors_fold3.mem", f3);
        $readmemh("generated/vectors_coarse.mem", coarse);
        $readmemh("generated/vectors_result.mem", expected);
        for (integer i = 0; i < `VECTOR_COUNT; i = i + 1) begin
            if ((^vx[i] === 1'bx) || (^vy[i] === 1'bx)
                || (^products[i] === 1'bx) || (^f1[i] === 1'bx)
                || (^f2[i] === 1'bx) || (^f3[i] === 1'bx)
                || (^coarse[i] === 1'bx) || (^expected[i] === 1'bx))
                $fatal(1, "Uninitialized test vector %0d: missing, truncated or invalid .mem input", i);
        end
        $display("Loaded %0d test vectors and checked simulation input files. Running reset/overlap warmup.", `VECTOR_COUNT);
        $fflush();
        if ($value$plusargs("CASES=%d", requested_cases)) begin end
        if (requested_cases < 4 || requested_cases > `VECTOR_COUNT)
            $fatal(1, "CASES must be between 4 and VECTOR_COUNT");
        if ($test$plusargs("TRACE")) begin
            $dumpfile("reports/overlap.vcd");
            $dumpvars(0, clk, reset, in_valid, in_ready, out_valid, out_ready,
                result, sent, received, dut.stage_a_active, dut.stage_b_active,
                dut.stage_c_active, dut.a_valid, dut.a_ready, dut.b_valid,
                dut.b_ready, dut.fold_done, dut.fold_number, dut.coarse_done);
        end
        repeat (4) @(posedge clk);
        @(negedge clk); reset = 0;
        // Cancel three transactions with the downstream stage deliberately blocked.
        wait (cycles >= WARMUP_CHECK);
        @(negedge clk);
        if (sent != 3 || !out_valid || !dut.b_valid || !dut.a_valid)
            $fatal(1, "Warmup did not fill the pipeline before reset");
        reset = 1;
        repeat (4) @(posedge clk);
        @(negedge clk);
        if (out_valid || in_ready) $fatal(1, "Handshake visible while reset asserted");
        checking = 1; limit = requested_cases; reset = 0;
        $display("Starting %0d checked transactions. Progress prints every 100 results.", limit);
        $fflush();
        wait (received == limit);
        repeat (10) @(negedge clk);
        if (sent != limit || product_count != limit || folded_count != limit
            || coarse_count != limit || fold_count[0] != limit
            || fold_count[1] != limit || fold_count[2] != limit)
            $fatal(1, "Missing or duplicate stage transactions");
        if (!overlap_ab || !overlap_abc || !input_stalls || !output_stalls)
            $fatal(1, "Pipeline overlap or backpressure coverage missing");
        if (limit == `VECTOR_COUNT && (!first_branch || !second_branch))
            $fatal(1, "Final correction branch coverage missing");
        fd = $fopen("reports/rtl_results.json", "w");
        if (!fd) $fatal(1, "Create reports directory before simulation");
        $fdisplay(fd, "{");
        $fdisplay(fd, "  \"status\": \"PASS\",");
        $fdisplay(fd, "  \"transactions\": %0d,", received);
        $fdisplay(fd, "  \"cycles\": %0d,", cycles);
        $fdisplay(fd, "  \"clock_hz\": 50000000,");
        $fdisplay(fd, "  \"rows_per_cycle\": %0d,", ROWS_PER_CYCLE);
        $fdisplay(fd, "  \"first_result_valid_latency_cycles\": %0d,", first_valid_latency);
        $fdisplay(fd, "  \"minimum_observed_input_interval_cycles\": %0d,", min_input_interval);
        $fdisplay(fd, "  \"minimum_observed_output_interval_cycles\": %0d,", min_output_interval);
        $fdisplay(fd, "  \"maximum_latency_including_test_stalls_cycles\": %0d,", max_latency);
        $fdisplay(fd, "  \"stage_a_busy_cycles_per_transaction\": %0.2f,", real'(busy_a) / received);
        $fdisplay(fd, "  \"stage_b_busy_cycles_per_transaction\": %0.2f,", real'(busy_b) / received);
        $fdisplay(fd, "  \"stage_c_busy_cycles_per_transaction\": %0.2f,", real'(busy_c) / received);
        $fdisplay(fd, "  \"steady_state_cycles_per_result\": %0.2f,",
                  real'(cycles - STALL_END) / received);
        $fdisplay(fd, "  \"overlap_ab_cycles\": %0d,", overlap_ab);
        $fdisplay(fd, "  \"overlap_abc_cycles\": %0d,", overlap_abc);
        $fdisplay(fd, "  \"first_correction_branch\": %0d,", first_branch);
        $fdisplay(fd, "  \"second_correction_branch\": %0d,", second_branch);
        $fdisplay(fd, "  \"reset_cancellation\": true,");
        $fdisplay(fd, "  \"backpressure\": true");
        $fdisplay(fd, "}");
        $fclose(fd);
        $display("PASS: %0d transactions; rows per cycle=%0d; first valid latency=%0d; minimum input interval=%0d cycles; total cycles=%0d",
                 received, ROWS_PER_CYCLE, first_valid_latency, min_input_interval, cycles);
        $finish;
    end
    initial begin
        wait (checking && cycles >= 70000);
        if ($test$plusargs("TRACE")) $dumpoff;
    end
endmodule
