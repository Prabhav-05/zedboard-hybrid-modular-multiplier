// Stage C: table reduction and fine correction.
//   Table: the 33 four-bit chunks above bit 1024 each select a full 1024-bit
//          residue from a wide ROM. Both block-RAM ports are used, so two
//          residues are read per cycle (17 reads) and added into a carry-save
//          accumulator. A two-cycle wide addition resolves the sum.
//   Fine:  the top seven bits of the 1030-bit sum select K1*M and K2*M = K1*M + M
//          from a second wide ROM. Both subtractions run in parallel; the second
//          result is used when it does not borrow.
module table_fine_stage (
    input  logic          clk, reset,
    input  logic          in_valid,
    output logic          in_ready,
    input  logic [1153:0] folded,
    output logic          out_valid,
    input  logic          out_ready,
    output logic [1023:0] result,
    output logic          active,
    output logic          coarse_done,
    output wire  [1029:0] coarse_value,
    output logic          selected_second
);
    typedef enum logic [2:0] {IDLE, TABLE, RESOLVE, FINE_SUB, HOLD} state_t;
    state_t state;
    logic [131:0]  chunks;         // remaining 4-bit table indices, least significant first
    logic [5:0]    chunk_index;    // even: this cycle reads chunks chunk_index and chunk_index+1
    logic          reading, rd_valid, rd_last;
    logic          r0, r1, f0, f1;
    logic [1039:0] s_acc, c_acc, accumulator;
    logic [1023:0] table_data, table_data2;
    logic [2079:0] fine_data;
    wire  [1039:0] coarse_sum, q1, q2;
    wire           cout2;

    (* rom_style = "block" *) logic [1023:0] residue_rom [0:527];
    (* rom_style = "block" *) logic [2079:0] correction_rom [0:127];
    initial begin
        $readmemh("generated/residue_rom.mem", residue_rom);
        $readmemh("generated/correction_rom.mem", correction_rom);
    end

    // Chunk 33 does not exist: on the last read, port B reads entry 0 and is masked.
    wire [9:0] addr_a = {chunk_index, chunks[3:0]};
    wire [9:0] addr_b = (chunk_index == 6'd32) ? 10'd0 : {chunk_index + 6'd1, chunks[7:4]};
    wire       fine_read = (state == RESOLVE) && r1;
    // A new transaction may enter in the same cycle the held result leaves.
    assign in_ready = !reset && ((state == IDLE) || (state == HOLD && out_ready));
    wire       accept = in_valid && in_ready;

    // Only registered reads touch these ROMs, allowing block-RAM inference.
    always_ff @(posedge clk) begin
        if (reading) begin
            table_data  <= residue_rom[addr_a];
            table_data2 <= residue_rom[addr_b];
        end
        if (fine_read) fine_data <= correction_rom[coarse_sum[1029:1023]];
    end

    function automatic logic [2079:0] csa(input logic [1039:0] u, v, w);
        return {((u & v) | (u & w) | (v & w)) << 1, u ^ v ^ w};
    endfunction
    wire [1039:0] t_a = {16'b0, table_data};
    wire [1039:0] t_b = rd_last ? 1040'b0 : {16'b0, table_data2};
    wire [2079:0] l1 = csa(s_acc, c_acc, t_a);
    wire [2079:0] l2 = csa(l1[1039:0], l1[2079:1040], t_b);
    wire [1039:0] s_new = l2[1039:0];
    wire [1039:0] c_new = l2[2079:1040];

    wide_add #(.W(1040)) coarse_add (
        .clk(clk), .en(r0), .x(s_acc), .y(c_acc), .cin(1'b0),
        .sum(coarse_sum), .cout()
    );
    wide_add #(.W(1040)) subtract_k1 (
        .clk(clk), .en(f0), .x(accumulator), .y(~fine_data[1039:0]),
        .cin(1'b1), .sum(q1), .cout()
    );
    wide_add #(.W(1040)) subtract_k2 (
        .clk(clk), .en(f0), .x(accumulator), .y(~fine_data[2079:1040]),
        .cin(1'b1), .sum(q2), .cout(cout2)
    );

    assign out_valid    = (state == HOLD) && !reset;
    assign active       = (state != IDLE) && (state != HOLD);
    assign coarse_value = accumulator[1029:0];

    // ---- control ----
    always_ff @(posedge clk) begin
        if (reset) begin
            state <= IDLE; reading <= 0; rd_valid <= 0; rd_last <= 0;
            r0 <= 0; r1 <= 0; f0 <= 0; f1 <= 0;
            chunk_index <= 0; coarse_done <= 0; selected_second <= 0;
        end else begin
            coarse_done <= 0;
            rd_valid <= reading;
            rd_last  <= reading && (chunk_index == 6'd32);
            r0 <= rd_valid && rd_last; r1 <= r0;
            f0 <= fine_read; f1 <= f0;
            if (accept) begin
                chunk_index <= 0; reading <= 1; state <= TABLE;
            end else case (state)
                TABLE: begin
                    if (reading) begin
                        chunk_index <= chunk_index + 6'd2;
                        if (chunk_index == 6'd32) reading <= 0;
                    end
                    if (rd_valid && rd_last) state <= RESOLVE;
                end
                RESOLVE: if (r1) begin
                    // The correction entry is read in this same cycle (fine_read).
                    coarse_done <= 1;
                    state <= FINE_SUB;
                end
                FINE_SUB: if (f1) begin
                    // cout2 = 1 means accumulator >= K2*M, so the second candidate is valid.
                    selected_second <= cout2;
                    state <= HOLD;
                end
                HOLD: if (out_ready) state <= IDLE;
                default: ;
            endcase
        end
    end

    // ---- datapath registers (no reset: only read while their valid flags are high) ----
    always_ff @(posedge clk) begin
        if (state == RESOLVE && r1) accumulator <= coarse_sum;
        if (state == FINE_SUB && f1) result <= cout2 ? q2[1023:0] : q1[1023:0];
        if (accept) begin
            chunks <= {2'b0, folded[1153:1024]};
            s_acc  <= {16'b0, folded[1023:0]};
            c_acc  <= '0;
        end else begin
            if (reading) chunks <= chunks >> 8;
            if (rd_valid) begin
                s_acc <= s_new;
                c_acc <= c_new;
            end
        end
    end
endmodule
