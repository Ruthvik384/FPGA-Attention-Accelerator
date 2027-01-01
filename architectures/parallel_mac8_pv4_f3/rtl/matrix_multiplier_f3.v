`timescale 1ns / 1ps

module matrix_multiplier_f3 (
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [2047:0] Q,
    input wire [2047:0] K,

    output reg [32767:0] scores,
    output reg done,
    output reg busy
);

    // Input matrix storage

    reg [2047:0] q_reg;
    reg [2047:0] k_reg;

    // 1024 score indices

    reg [10:0] issue;
    wire [9:0] index = issue[9:0];

    // Selected input rows

    reg [63:0] q_row_reg;
    reg [63:0] k_row_reg;

    // Eight signed parallel multipliers

    (* use_dsp = "yes" *)
    reg signed [15:0] product [0:7];

    // Pipelined adder tree

    reg signed [16:0] pair_sum [0:3];
    reg signed [17:0] quad_sum [0:1];
    reg signed [18:0] final_sum;

    // Pipeline validity and address tags

    reg [4:0] valid;
    reg [9:0] tag0, tag1, tag2, tag3, tag4;

    // Stage 1: Select Q and K rows

    always @(posedge clk) begin

        if(busy && issue < 11'd1024) begin

            q_row_reg <=
                q_reg[64*index[9:5]+:64];

            k_row_reg <=
                k_reg[64*index[4:0]+:64];

        end

    end

    // Stage 2: Parallel signed multiplication

    genvar g;

    generate
        for(g=0; g<8; g=g+1) begin: MAC

            always @(posedge clk) begin

                if(busy && valid[0]) begin

                    product[g] <=
                        $signed(q_row_reg[8*g+:8]) *
                        $signed(k_row_reg[8*g+:8]);

                end

            end

        end
    endgenerate

    // Output score registers

    genvar w;

    generate
        for(w=0; w<1024; w=w+1) begin: WORD

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)

                    scores[32*w+:32] <= 0;

                else if(!busy && start)

                    scores[32*w+:32] <= 0;

                else if(busy && valid[4] && tag4 == w)

                    scores[32*w+:32] <=
                        {{13{final_sum[18]}},final_sum};

            end

        end
    endgenerate

    integer i;

    // Pipeline controller

    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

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

            for(i=0;i<4;i=i+1)
                pair_sum[i] <= 0;

            for(i=0;i<2;i=i+1)
                quad_sum[i] <= 0;

        end else begin

            done <= 0;

            if(!busy) begin

                valid <= 0;

                if(start) begin

                    q_reg <= Q;
                    k_reg <= K;

                    issue <= 0;
                    busy <= 1;

                end

            end else begin

                // Stage 1: Issue score indices

                valid[0] <= (issue < 11'd1024);

                if(issue < 11'd1024) begin

                    tag0 <= index;
                    issue <= issue + 1'b1;

                end

                // Stage 2: Multiplication tag

                valid[1] <= valid[0];

                if(valid[0])
                    tag1 <= tag0;

                // Stage 3: Eight products to four sums

                valid[2] <= valid[1];

                if(valid[1]) begin

                    for(i=0;i<4;i=i+1)

                        pair_sum[i] <=
                            product[2*i] +
                            product[2*i+1];

                    tag2 <= tag1;

                end

                // Stage 4: Four sums to two sums

                valid[3] <= valid[2];

                if(valid[2]) begin

                    quad_sum[0] <=
                        pair_sum[0] + pair_sum[1];

                    quad_sum[1] <=
                        pair_sum[2] + pair_sum[3];

                    tag3 <= tag2;

                end

                // Stage 5: Final dot product

                valid[4] <= valid[3];

                if(valid[3]) begin

                    final_sum <=
                        quad_sum[0] + quad_sum[1];

                    tag4 <= tag3;

                end

                // Last score completed

                if(valid[4] && tag4 == 10'd1023) begin

                    busy <= 0;
                    done <= 1;

                end

            end

        end

    end

endmodule