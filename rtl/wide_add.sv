// Wide adder: one register stage plus combinational carry resolution.
//   Clock (en): every CH-bit chunk adds with no incoming carry and records
//               whether it generates a carry (g) or would propagate one (p).
//   After it:   chunk carries ripple through the short g/p chain and each chunk
//               that receives a carry is incremented (combinational).
// No carry chain is longer than CH bits. sum/cout are valid from the cycle after
// en and hold until the next en.
module wide_add #(
    parameter int W  = 2048,
    parameter int CH = 256
) (
    input  logic         clk,
    input  logic         en,
    input  logic [W-1:0] x, y,
    input  logic         cin,
    output wire  [W-1:0] sum,
    output wire          cout
);
    localparam int N = (W + CH) / CH;   // ceil((W+1)/CH): room for the carry out
    localparam int P = N * CH;

    wire [P-1:0] xp = {{(P-W){1'b0}}, x};
    wire [P-1:0] yp = {{(P-W){1'b0}}, y};
    logic [CH-1:0] s0 [N];
    logic [N-1:0]  g, p;
    logic [N:0]    c;
    logic [P-1:0]  full;

    always_ff @(posedge clk) begin
        if (en) begin
            for (int i = 0; i < N; i++) begin
                {g[i], s0[i]} <= {1'b0, xp[i*CH +: CH]} + {1'b0, yp[i*CH +: CH]}
                                 + ((i == 0) ? {{CH{1'b0}}, cin} : {(CH+1){1'b0}});
                // Chunk 0 already includes cin, so it never receives a carry.
                p[i] <= (i == 0) ? 1'b0 : &(xp[i*CH +: CH] ^ yp[i*CH +: CH]);
            end
        end
    end

    always_comb begin
        c[0] = 1'b0;
        for (int i = 0; i < N; i++) c[i+1] = g[i] | (p[i] & c[i]);
        for (int i = 0; i < N; i++) full[i*CH +: CH] = s0[i] + {{(CH-1){1'b0}}, c[i]};
    end

    assign sum  = full[W-1:0];
    assign cout = full[W];
endmodule
