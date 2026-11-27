// Stage B: three folds P = high * (2^split mod M) + low, at splits 1536, 1281, 1153.
// Each fold is a single row_mul pass: high is the multiplier operand, and low is
// absorbed as init (its upper bits) plus inj (its lowest 16*words bits), so no
// separate addition pass is needed. The next fold starts in the same cycle the
// previous one finishes, directly from the multiplier result.
module folding_stage #(
    parameter int R = 1
) (
    input  logic          clk, reset,
    input  logic          in_valid,
    output logic          in_ready,
    input  logic [2047:0] in_product,
    output logic          out_valid,
    input  logic          out_ready,
    output wire  [1153:0] folded,
    output logic          active,
    // Observation signals: not additional transaction interfaces.
    output logic          fold_done,
    output logic [1:0]    fold_number,
    output wire  [2047:0] fold_value
);
    import hybrid_constants_pkg::*;
    localparam int VW = 1540;                    // every fold result is below 2^1537
    localparam int N2 = R * ((9 + R - 1) / R);   // fold-3 high words, rounded up to R
    localparam int W0 = 512, W1 = 256, W2 = 16 * N2;
    localparam logic [6:0] ST0 = 32 / R, ST1 = 16 / R, ST2 = N2 / R;

    typedef enum logic [1:0] {IDLE, RUN, HOLD} state_t;
    state_t state;
    logic [1:0]    fold_index;
    logic [2047:0] value;
    wire           mul_done;
    wire [VW-1:0]  mul_result;

    // A new transaction may enter in the same cycle the held result leaves.
    assign in_ready = !reset && ((state == IDLE) || (state == HOLD && out_ready));
    wire start_first = in_valid && in_ready;
    wire start_next  = (state == RUN) && mul_done && (fold_index != 2'd2) && !reset;
    wire [1:0] next_fold = start_first ? 2'd0 : fold_index + 2'd1;
    wire [2047:0] src = start_first ? in_product : {{(2048-VW){1'b0}}, mul_result};

    logic [511:0]  a_top, inj_top;
    logic [VW-1:0] init;
    logic [1023:0] constant_value;
    logic [6:0]    steps;
    always_comb begin
        a_top = '0; inj_top = '0; init = '0;
        case (next_fold)
            2'd0: begin
                a_top   = src[1536 +: W0];
                inj_top = src[0 +: W0];
                init    = src[1535:W0];
                constant_value = FOLD_C0; steps = ST0;
            end
            2'd1: begin
                a_top[511 -: W1]   = src[1281 +: W1];
                inj_top[511 -: W1] = src[0 +: W1];
                init    = src[1280:W1];
                constant_value = FOLD_C1; steps = ST1;
            end
            default: begin
                a_top[511 -: W2]   = src[1153 +: W2];
                inj_top[511 -: W2] = src[0 +: W2];
                init    = src[1152:W2];
                constant_value = FOLD_C2; steps = ST2;
            end
        endcase
    end

    row_mul #(.R(R), .AW(512), .VW(VW)) multiplier (
        .clk(clk), .reset(reset), .start(start_first || start_next),
        .a_top(a_top), .inj_top(inj_top), .steps(steps), .b(constant_value),
        .init(init), .busy(), .done(mul_done), .result(mul_result)
    );

    assign out_valid  = (state == HOLD) && !reset;
    assign active     = (state == RUN);
    assign folded     = value[1153:0];
    assign fold_value = value;

    // Datapath register: no reset (only read while fold_done or out_valid is high),
    // which keeps the reset net's fan-out small.
    always_ff @(posedge clk) begin
        if (state == RUN && mul_done) value <= {{(2048-VW){1'b0}}, mul_result};
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state <= IDLE; fold_index <= 0;
            fold_done <= 0; fold_number <= 0;
        end else begin
            fold_done <= 0;
            if (start_first) begin
                fold_index <= 0;
                state <= RUN;
            end else case (state)
                RUN: if (mul_done) begin
                    fold_done <= 1;
                    fold_number <= fold_index;
                    if (fold_index == 2'd2) state <= HOLD;
                    else fold_index <= fold_index + 2'd1;
                end
                HOLD: if (out_ready) state <= IDLE;
                default: ;
            endcase
        end
    end
endmodule
