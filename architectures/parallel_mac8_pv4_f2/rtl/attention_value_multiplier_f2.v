`timescale 1ns / 1ps

module attention_value_multiplier_f2 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [4351:0] P,
    input wire [1023:0] V,

    output reg [2047:0] O,

    output reg done,
    output reg busy

);

    // =========================================
    // INPUT STORAGE
    // =========================================

    reg [4351:0] p_reg;

    reg [1023:0] v_reg;

    // =========================================
    // ADDRESS GENERATION
    // =========================================

    // 128 outputs, four groups per output.

    reg [9:0] issue;

    wire [6:0] out_idx = issue[8:2];

    wire [1:0] group_sel = issue[1:0];

    wire [3:0] row_idx = out_idx[6:3];

    wire [2:0] col_idx = out_idx[2:0];

    // =========================================
    // FOUR PARALLEL LANES
    // =========================================

    wire [3:0] lane [0:3];

    wire signed [17:0] p_lane [0:3];

    wire signed [7:0] v_lane [0:3];

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1)
        begin : LANE

            assign lane[g] =
                {group_sel, 2'b00} + g;

            assign p_lane[g] = $signed({

                1'b0,

                p_reg[
                    17*(16*row_idx + lane[g]) +: 17
                ]

            });

            assign v_lane[g] = $signed(

                v_reg[
                    8*(8*lane[g] + col_idx) +: 8
                ]

            );

        end

    endgenerate

    // =========================================
    // PIPELINE REGISTERS
    // =========================================

    reg signed [25:0] product [0:3];

    reg signed [26:0] pair_sum [0:1];

    reg signed [27:0] group_sum;

    reg signed [29:0] running_sum;

    reg signed [29:0] full_sum;

    reg [3:0] valid;

    reg [8:0] tag0;
    reg [8:0] tag1;
    reg [8:0] tag2;

    reg [6:0] tag3;

    // =========================================
    // ROUNDING TO NEAREST INTEGER
    // =========================================

    // Exact half ties round toward +infinity.

    wire signed [30:0] rounded =

        (

            $signed({full_sum[29], full_sum})

            + 31'sd32768

        ) >>> 16;

    // =========================================
    // MAIN PIPELINE
    // =========================================

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            p_reg <= 0;
            v_reg <= 0;

            O <= 0;

            done <= 0;
            busy <= 0;

            issue <= 0;
            valid <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;
            tag3 <= 0;

            group_sum <= 0;
            running_sum <= 0;
            full_sum <= 0;

            for (i = 0; i < 4; i = i + 1)

                product[i] <= 0;

            for (i = 0; i < 2; i = i + 1)

                pair_sum[i] <= 0;

        end

        else begin

            done <= 0;

            // =================================
            // START NEW OPERATION
            // =================================

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    p_reg <= P;
                    v_reg <= V;

                    O <= 0;

                    busy <= 1;

                    issue <= 0;

                end

            end

            else begin

                // =============================
                // STAGE 1: FOUR MULTIPLIERS
                // =============================

                valid[0] <= (issue < 10'd512);

                if (issue < 10'd512) begin

                    for (i = 0; i < 4; i = i + 1)

                        product[i] <=
                            p_lane[i] * v_lane[i];

                    tag0 <= issue[8:0];

                    issue <= issue + 1'b1;

                end

                // =============================
                // STAGE 2: ADDER TREE 4 -> 2
                // =============================

                valid[1] <= valid[0];

                if (valid[0]) begin

                    pair_sum[0] <=
                        product[0] + product[1];

                    pair_sum[1] <=
                        product[2] + product[3];

                    tag1 <= tag0;

                end

                // =============================
                // STAGE 3: ADDER TREE 2 -> 1
                // =============================

                valid[2] <= valid[1];

                if (valid[1]) begin

                    group_sum <=
                        pair_sum[0] + pair_sum[1];

                    tag2 <= tag1;

                end

                // =============================
                // STAGE 4: GROUP ACCUMULATION
                // =============================

                valid[3] <=

                    valid[2] &&

                    (tag2[1:0] == 2'd3);

                if (valid[2]) begin

                    // First group.

                    if (tag2[1:0] == 2'd0)

                        running_sum <= group_sum;

                    // Final group.

                    else if (tag2[1:0] == 2'd3)
                    begin

                        full_sum <=
                            running_sum + group_sum;

                        tag3 <= tag2[8:2];

                    end

                    // Intermediate groups.

                    else

                        running_sum <=
                            running_sum + group_sum;

                end

                // =============================
                // OUTPUT STORAGE
                // =============================

                if (valid[3]) begin

                    O[16*tag3 +: 16] <= rounded[15:0];

                    if (tag3 == 7'd127) begin

                        busy <= 0;

                        done <= 1;

                    end

                end

            end

        end

    end

endmodule