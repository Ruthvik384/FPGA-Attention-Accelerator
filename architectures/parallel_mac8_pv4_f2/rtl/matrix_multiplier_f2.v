`timescale 1ns / 1ps

module matrix_multiplier_f2 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [1023:0] Q,
    input wire [1023:0] K,

    output reg [8191:0] scores,

    output reg done,
    output reg busy

);

    // =========================================
    // INPUT STORAGE
    // =========================================

    reg [1023:0] q_reg;
    reg [1023:0] k_reg;

    // =========================================
    // ISSUE COUNTER
    // =========================================

    reg [8:0] issue;

    wire [7:0] index = issue[7:0];

    // =========================================
    // PIPELINE REGISTERS
    // =========================================

    reg [63:0] q_row_reg;
    reg [63:0] k_row_reg;

    (* use_dsp = "yes" *)
    reg signed [15:0] product [0:7];

    reg signed [16:0] pair_sum [0:3];

    reg signed [17:0] quad_sum [0:1];

    reg signed [18:0] final_sum;

    reg [4:0] valid;

    // Score addresses through the pipeline.

    reg [7:0] tag0;
    reg [7:0] tag1;
    reg [7:0] tag2;
    reg [7:0] tag3;
    reg [7:0] tag4;

    // =========================================
    // PIPELINE STAGE 1
    // SELECT Q AND K ROWS
    // =========================================

    always @(posedge clk) begin

        if (busy && issue < 9'd256) begin

            q_row_reg <=
                q_reg[64*index[7:4] +: 64];

            k_row_reg <=
                k_reg[64*index[3:0] +: 64];

        end

    end

    // =========================================
    // PIPELINE STAGE 2
    // EIGHT PARALLEL MULTIPLIERS
    // =========================================

    genvar g;

    generate

        for (g = 0; g < 8; g = g + 1) begin : MAC

            always @(posedge clk) begin

                if (busy && valid[0])

                    product[g] <=

                        $signed(q_row_reg[8*g +: 8])

                        *

                        $signed(k_row_reg[8*g +: 8]);

            end

        end

    endgenerate

    // =========================================
    // SCORE OUTPUT STORAGE
    // =========================================

    genvar w;

    generate

        for (w = 0; w < 256; w = w + 1)
        begin : WORD

            always @(posedge clk or negedge rst_n)
            begin

                if (!rst_n)

                    scores[32*w +: 32] <= 0;

                else if (!busy && start)

                    scores[32*w +: 32] <= 0;

                else if (
                    busy &&
                    valid[4] &&
                    tag4 == w
                )

                    scores[32*w +: 32] <=
                        {{13{final_sum[18]}}, final_sum};

            end

        end

    endgenerate

    // =========================================
    // PIPELINE CONTROL
    // =========================================

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            q_reg <= 0;
            k_reg <= 0;

            issue <= 0;
            valid <= 0;

            done <= 0;
            busy <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;
            tag3 <= 0;
            tag4 <= 0;

            final_sum <= 0;

            for (i = 0; i < 4; i = i + 1)

                pair_sum[i] <= 0;

            for (i = 0; i < 2; i = i + 1)

                quad_sum[i] <= 0;

        end

        else begin

            done <= 0;

            // =================================
            // START NEW MATRIX OPERATION
            // =================================

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    q_reg <= Q;
                    k_reg <= K;

                    issue <= 0;

                    busy <= 1;

                end

            end

            else begin

                // =============================
                // STAGE 1: ISSUE ADDRESS
                // =============================

                valid[0] <= (issue < 9'd256);

                if (issue < 9'd256) begin

                    tag0 <= index;

                    issue <= issue + 1'b1;

                end

                // =============================
                // STAGE 2: MULTIPLICATION
                // =============================

                valid[1] <= valid[0];

                if (valid[0])

                    tag1 <= tag0;

                // =============================
                // STAGE 3: ADDER TREE 8 -> 4
                // =============================

                valid[2] <= valid[1];

                if (valid[1]) begin

                    for (i = 0; i < 4; i = i + 1)

                        pair_sum[i] <=
                            product[2*i] +
                            product[2*i+1];

                    tag2 <= tag1;

                end

                // =============================
                // STAGE 4: ADDER TREE 4 -> 2
                // =============================

                valid[3] <= valid[2];

                if (valid[2]) begin

                    quad_sum[0] <=
                        pair_sum[0] + pair_sum[1];

                    quad_sum[1] <=
                        pair_sum[2] + pair_sum[3];

                    tag3 <= tag2;

                end

                // =============================
                // STAGE 5: ADDER TREE 2 -> 1
                // =============================

                valid[4] <= valid[3];

                if (valid[3]) begin

                    final_sum <=
                        quad_sum[0] + quad_sum[1];

                    tag4 <= tag3;

                end

                // =============================
                // FINAL SCORE COMPLETED
                // =============================

                if (
                    valid[4] &&
                    tag4 == 8'd255
                ) begin

                    busy <= 0;

                    done <= 1;

                end

            end

        end

    end

endmodule