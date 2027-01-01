`timescale 1ns / 1ps

module matrix_multiplier_f5 (
    input wire clk, rst_n, start,

    input wire [63:0] Q_row,
    input wire [2047:0] K,

    output reg [1023:0] scores,
    output reg done, busy
);

    // Input storage
    reg [63:0] q_reg;
    reg [2047:0] k_reg;

    reg [5:0] issue;

    reg [63:0] k_row_reg;

    // Eight parallel signed multipliers
    (* use_dsp = "yes" *)
    reg signed [15:0] product [0:7];

    // Pipelined adder tree
    reg signed [16:0] pair_sum [0:3];
    reg signed [17:0] quad_sum [0:1];
    reg signed [18:0] final_sum;

    // Pipeline control
    reg [4:0] valid;

    reg [4:0] tag0, tag1, tag2, tag3, tag4;

    // Stage 1: Select key vector
    always @(posedge clk) begin

        if (!busy && start) begin
            q_reg <= Q_row;
            k_reg <= K;
        end

        if (busy && issue < 6'd32)
            k_row_reg <=
                k_reg[64*issue[4:0]+:64];

    end

    // Stage 2: Eight parallel multiplications
    genvar g;

    generate
        for(g=0; g<8; g=g+1) begin: MAC

            always @(posedge clk) begin

                if(busy && valid[0])

                    product[g] <=
                        $signed(q_reg[8*g+:8]) *
                        $signed(k_row_reg[8*g+:8]);

            end

        end
    endgenerate

    // Stages 3, 4 and 5: Adder tree
    integer i;

    always @(posedge clk) begin

        if(busy && valid[1])

            for(i=0; i<4; i=i+1)

                pair_sum[i] <=
                    product[2*i] +
                    product[2*i+1];

        if(busy && valid[2]) begin

            quad_sum[0] <=
                pair_sum[0] + pair_sum[1];

            quad_sum[1] <=
                pair_sum[2] + pair_sum[3];

        end

        if(busy && valid[3])

            final_sum <=
                quad_sum[0] + quad_sum[1];

    end

    // Store only one score row
    genvar w;

    generate
        for(w=0; w<32; w=w+1) begin: WORD

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)

                    scores[32*w+:32] <= 0;

                else if(busy && valid[4] && tag4==w)

                    scores[32*w+:32] <=
                        {{13{final_sum[18]}},final_sum};

            end

        end
    endgenerate

    // Pipeline controller
    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            issue <= 0;
            valid <= 0;

            done <= 0;
            busy <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;
            tag3 <= 0;
            tag4 <= 0;

        end else begin

            done <= 0;

            if(!busy) begin

                valid <= 0;

                if(start) begin

                    issue <= 0;
                    busy <= 1;

                end

            end else begin

                valid[0] <= issue < 6'd32;

                if(issue < 6'd32) begin

                    tag0 <= issue[4:0];
                    issue <= issue + 1'b1;

                end

                valid[1] <= valid[0];

                if(valid[0])
                    tag1 <= tag0;

                valid[2] <= valid[1];

                if(valid[1])
                    tag2 <= tag1;

                valid[3] <= valid[2];

                if(valid[2])
                    tag3 <= tag2;

                valid[4] <= valid[3];

                if(valid[3])
                    tag4 <= tag3;

                // Last score completed
                if(valid[4] && tag4 == 5'd31) begin

                    done <= 1;
                    busy <= 0;

                end

            end

        end

    end

endmodule
