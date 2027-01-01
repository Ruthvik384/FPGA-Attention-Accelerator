`timescale 1ns / 1ps

module attention_value_multiplier_f5 (

    input wire clk, rst_n, start,

    input wire [543:0] P,
    input wire [2047:0] V,

    output reg [127:0] O,

    output reg done, busy

);

    // Row-wise probability storage
    reg [543:0] p_reg;

    // Complete value matrix
    reg [2047:0] v_reg;

    // 64 groups per output row
    reg [6:0] issue;

    wire [2:0] col_idx = issue[5:3];
    wire [2:0] group_sel = issue[2:0];

    wire signed [17:0] p_lane [0:3];
    wire signed [7:0] v_lane [0:3];

    // Four parallel multipliers
    (* use_dsp = "yes" *)
    reg signed [25:0] product [0:3];

    genvar g;

    generate

        for(g=0; g<4; g=g+1) begin: LANE

            localparam [1:0] L = g;

            wire [4:0] lane_idx =
                {group_sel,L};

            assign p_lane[g] =
                $signed({
                    1'b0,
                    p_reg[17*lane_idx+:17]
                });

            assign v_lane[g] =
                $signed(
                    v_reg[8*{lane_idx,col_idx}+:8]
                );

            always @(posedge clk) begin

                if(busy && issue < 7'd64)

                    product[g] <=
                        p_lane[g] * v_lane[g];

            end

        end

    endgenerate

    // Adder tree and accumulation
    reg signed [26:0] pair_sum [0:1];

    reg signed [27:0] group_sum;

    reg signed [30:0] running_sum;
    reg signed [30:0] full_sum;

    // Pipeline control
    reg [3:0] valid;

    reg [5:0] tag0, tag1, tag2;
    reg [2:0] tag3;

    // Same rounding convention as F3
    wire signed [31:0] rounded =

        ($signed({full_sum[30],full_sum})
         + 32'sd32768) >>> 16;

    // Arithmetic datapath
    always @(posedge clk) begin

        if(!busy && start) begin

            p_reg <= P;
            v_reg <= V;

        end

        // Pairwise addition
        if(busy && valid[0]) begin

            pair_sum[0] <=
                product[0] + product[1];

            pair_sum[1] <=
                product[2] + product[3];

        end

        // Sum four products
        if(busy && valid[1])

            group_sum <=
                pair_sum[0] + pair_sum[1];

        // Accumulate eight groups
        if(busy && valid[2]) begin

            if(tag2[2:0] == 3'd0)

                running_sum <= group_sum;

            else if(tag2[2:0] == 3'd7)

                full_sum <=
                    running_sum + group_sum;

            else

                running_sum <=
                    running_sum + group_sum;

        end

    end

    // Controller and output storage
    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            O <= 0;

            done <= 0;
            busy <= 0;

            issue <= 0;
            valid <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;
            tag3 <= 0;

        end else begin

            done <= 0;

            if(!busy) begin

                valid <= 0;

                if(start) begin

                    busy <= 1;
                    issue <= 0;

                end

            end else begin

                valid[0] <= issue < 7'd64;

                if(issue < 7'd64) begin

                    tag0 <= issue[5:0];
                    issue <= issue + 1'b1;

                end

                valid[1] <= valid[0];

                if(valid[0])
                    tag1 <= tag0;

                valid[2] <= valid[1];

                if(valid[1])
                    tag2 <= tag1;

                valid[3] <= valid[2] &&
                            tag2[2:0] == 3'd7;

                if(valid[2] &&
                   tag2[2:0] == 3'd7)

                    tag3 <= tag2[5:3];

                // Store rounded INT16 result
                if(valid[3]) begin

                    O[16*tag3+:16] <=
                        rounded[15:0];

                    if(tag3 == 3'd7) begin

                        busy <= 0;
                        done <= 1;

                    end

                end

            end

        end

    end

endmodule
