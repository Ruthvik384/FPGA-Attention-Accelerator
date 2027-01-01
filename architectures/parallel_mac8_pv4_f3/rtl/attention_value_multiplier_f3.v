`timescale 1ns / 1ps

module attention_value_multiplier_f3 (
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [17407:0] P,
    input wire [2047:0] V,

    output reg [4095:0] O,
    output reg done,
    output reg busy
);

    // Input registers

    reg [17407:0] p_reg;
    reg [2047:0] v_reg;

    // 2048 groups, eight groups per output

    reg [11:0] issue;

    wire [7:0] out_idx =
        issue[10:3];

    wire [2:0] group_sel =
        issue[2:0];

    wire [4:0] row_idx =
        out_idx[7:3];

    wire [2:0] col_idx =
        out_idx[2:0];

    // Parallel input lanes

    wire [4:0] lane [0:3];

    wire signed [17:0] p_lane [0:3];
    wire signed [7:0] v_lane [0:3];

    genvar g;

    generate

        for(g=0;g<4;g=g+1) begin: LANE

            assign lane[g] =
                {group_sel,2'b00}+g;

            assign p_lane[g] =
                $signed({
                    1'b0,
                    p_reg[17*(32*row_idx+
                              lane[g])+:17]
                });

            assign v_lane[g] =
                $signed(
                    v_reg[8*(8*lane[g]+
                             col_idx)+:8]
                );

        end

    endgenerate

    // Four parallel multipliers

    reg signed [25:0] product [0:3];

    // Group reduction tree

    reg signed [26:0] pair_sum [0:1];
    reg signed [27:0] group_sum;

    // Accumulate eight groups

    reg signed [30:0] running_sum;
    reg signed [30:0] full_sum;

    // Pipeline control

    reg [3:0] valid;

    reg [10:0] tag0, tag1, tag2;
    reg [7:0] tag3;

    // Fixed-point round-to-nearest,
    // with half ties toward positive infinity

    wire signed [31:0] rounded =
        ($signed({full_sum[30],full_sum})
         + 32'sd32768) >>> 16;

    integer i;

    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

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

            for(i=0;i<4;i=i+1)
                product[i] <= 0;

            for(i=0;i<2;i=i+1)
                pair_sum[i] <= 0;

        end else begin

            done <= 0;

            if(!busy) begin

                valid <= 0;

                if(start) begin

                    p_reg <= P;
                    v_reg <= V;

                    O <= 0;
                    busy <= 1;
                    issue <= 0;

                end

            end else begin

                // Stage 1: Four parallel multiplications

                valid[0] <= (issue < 12'd2048);

                if(issue < 12'd2048) begin

                    for(i=0;i<4;i=i+1)

                        product[i] <=
                            p_lane[i] * v_lane[i];

                    tag0 <= issue[10:0];

                    issue <= issue + 1'b1;

                end

                // Stage 2: Four products to two sums

                valid[1] <= valid[0];

                if(valid[0]) begin

                    pair_sum[0] <=
                        product[0] + product[1];

                    pair_sum[1] <=
                        product[2] + product[3];

                    tag1 <= tag0;

                end

                // Stage 3: Group summation

                valid[2] <= valid[1];

                if(valid[1]) begin

                    group_sum <=
                        pair_sum[0] + pair_sum[1];

                    tag2 <= tag1;

                end

                // Stage 4: Accumulate eight groups

                valid[3] <=
                    valid[2] &&
                    (tag2[2:0] == 3'd7);

                if(valid[2]) begin

                    if(tag2[2:0] == 3'd0) begin

                        running_sum <= group_sum;

                    end else if(tag2[2:0] == 3'd7) begin

                        full_sum <=
                            running_sum + group_sum;

                        tag3 <= tag2[10:3];

                    end else begin

                        running_sum <=
                            running_sum + group_sum;

                    end

                end

                // Stage 5: Store rounded INT16 output

                if(valid[3]) begin

                    O[16*tag3+:16] <= rounded[15:0];

                    if(tag3 == 8'd255) begin

                        busy <= 0;
                        done <= 1;

                    end

                end

            end

        end

    end

endmodule