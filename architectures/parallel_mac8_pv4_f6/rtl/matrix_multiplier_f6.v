`timescale 1ns / 1ps

module matrix_multiplier_f6 (

    input wire clk,
    input wire rst_n,
    input wire start,

    // Query row selection

    input wire [4:0] query_row,

    // Memory read interface

    output wire q_en,
    output wire k_en,

    output wire [4:0] q_addr,
    output wire [4:0] k_addr,

    input wire [63:0] q_data,
    input wire [63:0] k_data,

    // Score row output

    output reg [1023:0] scores,

    output reg done,
    output reg busy

);

    // ========================================
    // PIPELINE CONTROL
    // ========================================

    reg [5:0] issue;

    reg [4:0] valid;

    reg [4:0] tag0;
    reg [4:0] tag1;
    reg [4:0] tag2;
    reg [4:0] tag3;
    reg [4:0] tag4;

    // ========================================
    // MEMORY READ CONTROL
    // ========================================

    assign q_en = rst_n && !busy && start;

    assign q_addr = query_row;

    assign k_en =
        rst_n &&
        busy &&
        (issue < 6'd32);

    assign k_addr = issue[4:0];

    // ========================================
    // ARITHMETIC PIPELINE
    // ========================================

    (* use_dsp = "yes" *)
    reg signed [15:0] product [0:7];

    reg signed [16:0] pair_sum [0:3];

    reg signed [17:0] quad_sum [0:1];

    reg signed [18:0] final_sum;

    // ========================================
    // EIGHT PARALLEL MULTIPLIERS
    // ========================================

    genvar g;

    generate

        for (g = 0; g < 8; g = g + 1)
        begin: MAC

            always @(posedge clk) begin

                if (busy && valid[0])

                    product[g] <=

                        $signed(q_data[8*g+:8]) *

                        $signed(k_data[8*g+:8]);

            end

        end

    endgenerate

    // ========================================
    // SCORE ROW OUTPUT STORAGE
    // ========================================

    genvar w;

    generate

        for (w = 0; w < 32; w = w + 1)
        begin: WORD

            always @(posedge clk or negedge rst_n)
            begin

                if (!rst_n)

                    scores[32*w+:32] <= 0;

                else if (!busy && start)

                    scores[32*w+:32] <= 0;

                else if (
                    busy &&
                    valid[4] &&
                    tag4 == w
                )

                    scores[32*w+:32] <= {
                        {13{final_sum[18]}},
                        final_sum
                    };

            end

        end

    endgenerate

    // ========================================
    // PIPELINE CONTROLLER
    // ========================================

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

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

        end else begin

            done <= 0;

            // =================================
            // IDLE
            // =================================

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    issue <= 0;

                    busy <= 1;

                end

            end else begin

                // =============================
                // STAGE 1: ISSUE MEMORY READ
                // =============================

                valid[0] <= k_en;

                if (k_en) begin

                    tag0 <= k_addr;

                    issue <= issue + 1'b1;

                end

                // =============================
                // STAGE 2: MULTIPLICATION
                // =============================

                valid[1] <= valid[0];

                if (valid[0])

                    tag1 <= tag0;

                // =============================
                // STAGE 3: PAIR SUM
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
                // STAGE 4: QUAD SUM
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
                // STAGE 5: FINAL SUM
                // =============================

                valid[4] <= valid[3];

                if (valid[3]) begin

                    final_sum <=

                        quad_sum[0] + quad_sum[1];

                    tag4 <= tag3;

                end

                // =============================
                // COMPLETION
                // =============================

                if (
                    valid[4] &&
                    tag4 == 5'd31
                ) begin

                    busy <= 0;

                    done <= 1;

                end

            end

        end

    end

endmodule