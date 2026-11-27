// Row-parallel multiply-accumulate engine.
//
//   result = a * b + init * 2^(16*R*steps) + inj
//
// a and inj are top-aligned in AW-bit registers and are consumed most significant
// first (Horner order): each step the accumulator shifts left by 16*R bits and adds
// R complete rows (one 16-bit word of a times all of b).
//
// Each row uses 43 DSP multipliers of 16 x 24 bits (43 x 24 = 1032 >= 1024 bits of b),
// so the engine uses 43*R DSPs. Products from even and odd 24-bit chunks do not
// overlap, so each row forms two partial-product vectors. They are added into a
// carry-save (sum, carry) accumulator, so no long carry chain is evaluated per step.
// The inj word for each step occupies the zero bits created by the shift.
//
// Exactness: every carry-save component is nonnegative and their sum never exceeds
// the final result, so VW bits suffice whenever the final result is below 2^VW.
//
// Timing from the start pulse: steps issue cycles, one compress cycle, then one
// wide-addition register cycle. done pulses for one cycle when result is valid;
// result then holds until steps+2 cycles after the next start.
module row_mul #(
    parameter int R  = 1,      // rows per step: 1 or 2
    parameter int AW = 1024,   // a / inj shift-register width
    parameter int VW = 2048    // accumulator and result width
) (
    input  logic          clk, reset,
    input  logic          start,
    input  logic [AW-1:0] a_top, inj_top,
    input  logic [6:0]    steps,
    input  logic [1023:0] b,
    input  logic [VW-1:0] init,
    output logic          busy,
    output logic          done,
    output wire  [VW-1:0] result
);
    localparam int CHUNKS = 43;
    localparam int SW = 16 * R;

    logic [AW-1:0] a_sh, inj_sh;
    logic [1031:0] b_reg;
    logic [6:0]    remaining;
    logic          issuing, pp_valid, pp_last, fin0;
    logic [SW-1:0] inj_d;
    logic [VW-1:0] s_acc, c_acc;
    (* use_dsp = "yes" *) logic [39:0] pp [R][CHUNKS];

    // ---- DSP partial products (one row of 43 multipliers per word) ----
    always_ff @(posedge clk) begin
        if (issuing) begin
            for (int r = 0; r < R; r++)
                for (int k = 0; k < CHUNKS; k++)
                    pp[r][k] <= a_sh[AW-SW + 16*r +: 16] * b_reg[24*k +: 24];
            inj_d <= inj_sh[AW-1 -: SW];
        end
    end

    logic [VW-1:0] pe [R], po [R];
    always_comb begin
        for (int r = 0; r < R; r++) begin
            pe[r] = '0;
            po[r] = '0;
            for (int k = 0; k < CHUNKS; k++)
                if (k % 2 == 0) pe[r][16*r + 24*k +: 40] = pp[r][k];
                else            po[r][16*r + 24*k +: 40] = pp[r][k];
        end
    end

    // ---- carry-save compression ----
    function automatic logic [2*VW-1:0] csa(input logic [VW-1:0] u, v, w);
        logic [VW-1:0] carry;
        carry = ((u & v) | (u & w) | (v & w)) << 1;
        return {carry, u ^ v ^ w};
    endfunction

    wire [VW-1:0] s_sh = {s_acc[VW-SW-1:0], inj_d};
    wire [VW-1:0] c_sh = {c_acc[VW-SW-1:0], {SW{1'b0}}};
    wire [VW-1:0] s_next, c_next;

    generate
        if (R == 1) begin : g_rows1
            wire [2*VW-1:0] l1 = csa(s_sh, c_sh, pe[0]);
            wire [2*VW-1:0] l2 = csa(l1[VW-1:0], l1[2*VW-1:VW], po[0]);
            assign s_next = l2[VW-1:0];
            assign c_next = l2[2*VW-1:VW];
        end else begin : g_rows2
            wire [2*VW-1:0] l1a = csa(s_sh, c_sh, pe[0]);
            wire [2*VW-1:0] l1b = csa(po[0], pe[1], po[1]);
            wire [2*VW-1:0] l2  = csa(l1a[VW-1:0], l1a[2*VW-1:VW], l1b[VW-1:0]);
            wire [2*VW-1:0] l3  = csa(l2[VW-1:0], l2[2*VW-1:VW], l1b[2*VW-1:VW]);
            assign s_next = l3[VW-1:0];
            assign c_next = l3[2*VW-1:VW];
        end
    endgenerate

    wide_add #(.W(VW)) final_add (
        .clk(clk), .en(fin0), .x(s_acc), .y(c_acc), .cin(1'b0),
        .sum(result), .cout()
    );

    assign busy = issuing | pp_valid | fin0;

    // ---- control ----
    always_ff @(posedge clk) begin
        if (reset) begin
            issuing <= 0; pp_valid <= 0; pp_last <= 0;
            fin0 <= 0; done <= 0; remaining <= 0;
        end else begin
            pp_valid <= issuing;
            pp_last  <= issuing && (remaining == 1);
            fin0     <= pp_valid && pp_last;
            done     <= fin0;
            if (start) begin
                issuing   <= 1;
                remaining <= steps;
            end else if (issuing) begin
                remaining <= remaining - 1'b1;
                if (remaining == 1) issuing <= 0;
            end
        end
    end

    // ---- datapath registers ----
    always_ff @(posedge clk) begin
        if (start) begin
            a_sh   <= a_top;
            inj_sh <= inj_top;
            b_reg  <= {8'b0, b};
            s_acc  <= init;
            c_acc  <= '0;
        end else begin
            if (issuing) begin
                a_sh   <= a_sh << SW;
                inj_sh <= inj_sh << SW;
            end
            if (pp_valid) begin
                s_acc <= s_next;
                c_acc <= c_next;
            end
        end
    end
endmodule
