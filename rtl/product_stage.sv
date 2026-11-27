// Stage A: full 2048-bit product X*Y using one row-parallel multiplier.
// 64/R steps of R rows each, plus three cycles to finish the carry-save sum.
module product_stage #(
    parameter int R = 1
) (
    input  logic          clk, reset,
    input  logic          in_valid,
    output logic          in_ready,
    input  logic [1023:0] a, b,
    output logic          out_valid,
    input  logic          out_ready,
    output wire  [2047:0] product,
    output logic          active
);
    localparam logic [6:0] STEPS = 64 / R;
    typedef enum logic [1:0] {IDLE, RUN, HOLD} state_t;
    state_t state;
    wire mul_done;
    // A new transaction may enter in the same cycle the held result leaves.
    assign in_ready = !reset && ((state == IDLE) || (state == HOLD && out_ready));
    wire start = in_valid && in_ready;

    row_mul #(.R(R), .AW(1024), .VW(2048)) multiplier (
        .clk(clk), .reset(reset), .start(start),
        .a_top(a), .inj_top(1024'b0), .steps(STEPS), .b(b), .init(2048'b0),
        .busy(), .done(mul_done), .result(product)
    );

    assign out_valid = (state == HOLD) && !reset;
    assign active    = (state == RUN);

    always_ff @(posedge clk) begin
        if (reset) state <= IDLE;
        else if (start) state <= RUN;
        else case (state)
            RUN:  if (mul_done) state <= HOLD;
            HOLD: if (out_ready) state <= IDLE;
            default: ;
        endcase
    end
endmodule
