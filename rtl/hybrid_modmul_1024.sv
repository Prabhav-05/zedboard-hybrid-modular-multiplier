// Three elastic macro stages. Each stage owns independent transaction state.
// A can multiply transaction N+1 while B folds N and C finishes N-1.
// ROWS_PER_CYCLE (1 or 2) sets how many 1024-bit rows stages A and B each process
// per clock: 43 DSPs per row per stage, so 86 or 172 DSPs in total.
module hybrid_modmul_1024 #(
    parameter int ROWS_PER_CYCLE = 1
) (
    input  logic          clk, reset,
    input  logic          in_valid,
    output logic          in_ready,
    input  logic [1023:0] x, y,
    output logic          out_valid,
    input  logic          out_ready,
    output wire [1023:0]  result
);
    wire a_valid, a_ready, b_valid, b_ready;
    wire [2047:0] product;
    wire [1153:0] folded;
    wire stage_a_active, stage_b_active, stage_c_active;
    wire fold_done, coarse_done, selected_second;
    wire [1:0] fold_number;
    wire [2047:0] fold_value;
    wire [1029:0] coarse_value;

    product_stage #(.R(ROWS_PER_CYCLE)) stage_a (
        .clk(clk), .reset(reset), .in_valid(in_valid), .in_ready(in_ready),
        .a(x), .b(y), .out_valid(a_valid), .out_ready(a_ready),
        .product(product), .active(stage_a_active)
    );
    folding_stage #(.R(ROWS_PER_CYCLE)) stage_b (
        .clk(clk), .reset(reset), .in_valid(a_valid), .in_ready(a_ready),
        .in_product(product), .out_valid(b_valid), .out_ready(b_ready),
        .folded(folded), .active(stage_b_active), .fold_done(fold_done),
        .fold_number(fold_number), .fold_value(fold_value)
    );
    table_fine_stage stage_c (
        .clk(clk), .reset(reset), .in_valid(b_valid), .in_ready(b_ready),
        .folded(folded), .out_valid(out_valid), .out_ready(out_ready),
        .result(result), .active(stage_c_active), .coarse_done(coarse_done),
        .coarse_value(coarse_value), .selected_second(selected_second)
    );
endmodule
