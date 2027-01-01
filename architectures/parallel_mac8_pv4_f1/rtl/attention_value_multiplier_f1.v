`timescale 1ns / 1ps

module attention_value_multiplier_f1 (

    input wire clk, rst_n, start,

    input wire [1087:0] P,

    input wire [511:0] V,

    output reg [1023:0] O,

    output reg done, busy

);

    reg [1087:0] p_reg;

    reg [511:0] v_reg;

    reg [7:0] issue;

    wire [5:0] out_idx = issue[6:1];

    wire group_sel = issue[0];

    wire [2:0] row_idx = out_idx[5:3];

    wire [2:0] col_idx = out_idx[2:0];

    wire [2:0] lane [0:3];

    wire signed [17:0] p_lane [0:3];

    wire signed [7:0] v_lane [0:3];

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1) begin: LANE

            assign lane[g] = group_sel ? g+4 : g;

            assign p_lane[g] = $signed({
                1'b0,
                p_reg[17*(8*row_idx+lane[g])+:17]
            });

            assign v_lane[g] = $signed(
                v_reg[8*(8*lane[g]+col_idx)+:8]
            );

        end

    endgenerate

    // Pipeline registers

    reg signed [25:0] product [0:3];

    reg signed [26:0] pair_sum [0:1];

    reg signed [27:0] group_sum;

    reg signed [27:0] first_sum;

    reg signed [28:0] full_sum;

    reg [3:0] valid;

    reg [6:0] tag0, tag1, tag2;

    reg [5:0] tag3;

    wire signed [29:0] rounded =
        ($signed({full_sum[28], full_sum})
        + 30'sd32768) >>> 16;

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
            first_sum <= 0;
            full_sum <= 0;

            for (i = 0; i < 4; i = i + 1)
                product[i] <= 0;

            for (i = 0; i < 2; i = i + 1)
                pair_sum[i] <= 0;

        end else begin

            done <= 0;

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    p_reg <= P;
                    v_reg <= V;

                    O <= 0;

                    busy <= 1;

                    issue <= 0;

                end

            end else begin

                // STAGE 1: Four parallel multiplications

                valid[0] <= (issue < 8'd128);

                if (issue < 8'd128) begin

                    for (i = 0; i < 4; i = i + 1)

                        product[i] <=
                            p_lane[i] * v_lane[i];

                    tag0 <= issue[6:0];

                    issue <= issue + 1'b1;

                end

                // STAGE 2: Pairwise addition

                valid[1] <= valid[0];

                if (valid[0]) begin

                    pair_sum[0] <=
                        product[0] + product[1];

                    pair_sum[1] <=
                        product[2] + product[3];

                    tag1 <= tag0;

                end

                // STAGE 3: Group summation

                valid[2] <= valid[1];

                if (valid[1]) begin

                    group_sum <=
                        pair_sum[0] + pair_sum[1];

                    tag2 <= tag1;

                end

                // STAGE 4: Combine two groups

                valid[3] <= valid[2] && tag2[0];

                if (valid[2]) begin

                    if (!tag2[0]) begin

                        first_sum <= group_sum;

                    end else begin

                        full_sum <= first_sum + group_sum;

                        tag3 <= tag2[6:1];

                    end

                end

                // STAGE 5: Round and store

                if (valid[3]) begin

                    O[16*tag3+:16] <= rounded[15:0];

                    if (tag3 == 6'd63) begin

                        busy <= 0;

                        done <= 1;

                    end

                end

            end

        end

    end

endmodule
