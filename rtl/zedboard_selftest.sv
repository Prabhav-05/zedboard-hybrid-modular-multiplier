// Optional physical board top: auto-runs 16 stored cases after clock lock.
// No ARM software, DDR, UART, or external 1024-bit GPIO is needed.
module zedboard_selftest #(
    parameter int ROWS_PER_CYCLE = 1
) (
    input  wire clk100,
    output wire [7:0] led
);
    wire clk50, locked;
    hybrid_clock clocking_ip (.clk_in1(clk100), .reset(1'b0),
                             .clk_out1(clk50), .locked(locked));
    (* ASYNC_REG = "TRUE" *) logic [2:0] reset_sync = 3'b111;
    always_ff @(posedge clk50) begin
        if (!locked) reset_sync <= 3'b111;
        else reset_sync <= {reset_sync[1:0], 1'b0};
    end
    // Separate final reset register; Vivado may replicate it to limit fan-out.
    (* max_fanout = 64 *) logic reset = 1'b1;
    always_ff @(posedge clk50) reset <= reset_sync[2];
    (* rom_style = "distributed" *) logic [3071:0] vectors [0:15];
    initial $readmemh("generated/board_vectors.mem", vectors);
    logic [3071:0] send_vector;
    logic [1023:0] expected;
    logic [4:0] sent, received;
    logic sending, failed;
    logic [25:0] heartbeat;
    wire in_ready, out_valid;
    wire [1023:0] result;
    wire in_valid = sending && (sent < 16);
    wire done = (received == 16);
    // Operand register: no reset (only presented while in_valid is high).
    always_ff @(posedge clk50) begin
        if (!reset && !sending && sent < 16) send_vector <= vectors[sent[3:0]];
    end
    always_ff @(posedge clk50) begin
        expected <= vectors[received[3:0]][1023:0];
        if (reset) begin
            sent <= 0; received <= 0; sending <= 0;
            failed <= 0; heartbeat <= 0;
        end else begin
            heartbeat <= heartbeat + 1'b1;
            if (!sending && sent < 16) begin
                sending <= 1;
            end else if (in_valid && in_ready) begin
                sent <= sent + 1'b1; sending <= 0;
            end
            if (out_valid) begin
                if (received >= 16 || result != expected) failed <= 1;
                if (received < 16) received <= received + 1'b1;
            end
        end
    end
    hybrid_modmul_1024 #(.ROWS_PER_CYCLE(ROWS_PER_CYCLE)) core (.clk(clk50), .reset(reset),
        .in_valid(in_valid), .in_ready(in_ready),
        .x(send_vector[3071:2048]), .y(send_vector[2047:1024]),
        .out_valid(out_valid), .out_ready(1'b1), .result(result));
    assign led = {received[3:0], heartbeat[25], failed, done && !failed, locked};
`ifdef HYBRID_ILA
    hybrid_ila debug_ip (.clk(clk50), .probe0(result), .probe1(expected),
        .probe2({received[3:0], failed, done, out_valid, in_valid}));
`endif
endmodule
