`timescale 1ns / 1ps

module scaling_unit_f3 (
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [32767:0] scores,

    output reg [32767:0] scaled_scores,
    output reg overflow,
    output reg done,
    output reg busy
);

    reg [32767:0] input_reg;

    reg [10:0] issue;
    reg [3:0] valid;

    reg [9:0] tag0, tag1, tag2, tag3;

    // 32 banks, each containing a selected score

    reg [31:0] bank [0:31];

    reg signed [31:0] score_reg;

    // Split multiplication for DSP mapping

    (* use_dsp = "yes" *)
    reg signed [32:0] product_lo;

    (* use_dsp = "yes" *)
    reg signed [31:0] product_hi;

    reg signed [47:0] product;

    // Signed 32-bit saturation detection

    wire fits =
        (&product[47:31]) ||
        (~|product[47:31]);

    wire [31:0] saturated =
        fits ? product[31:0] :
        (product[47] ?
         32'h80000000 :
         32'h7fffffff);

    // Bank selection

    genvar b;

    generate

        for(b=0;b<32;b=b+1) begin: BANK

            always @(posedge clk) begin

                if(busy && issue < 11'd1024)

                    bank[b] <=
                        input_reg[1024*b+
                                  32*issue[4:0]+:32];

            end

        end

    endgenerate

    // Pipelined arithmetic datapath

    always @(posedge clk) begin

        // Stage 2: Select bank

        if(busy && valid[0])

            score_reg <= bank[tag0[9:5]];

        // Stage 3: Partial multiplications

        if(busy && valid[1]) begin

            product_lo <=
                $signed({1'b0,score_reg[15:0]})
                * 16'sd23170;

            product_hi <=
                $signed(score_reg[31:16])
                * 16'sd23170;

        end

        // Stage 4: Reconstruct full product

        if(busy && valid[2])

            product <=
                $signed({product_hi,16'b0}) +
                $signed({{15{product_lo[32]}},
                         product_lo});

    end

    // Constant output word selection

    genvar w;

    generate

        for(w=0;w<1024;w=w+1) begin: WORD

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)

                    scaled_scores[32*w+:32] <= 0;

                else if(!busy && start)

                    scaled_scores[32*w+:32] <= 0;

                else if(busy && valid[3] && tag3 == w)

                    scaled_scores[32*w+:32] <= saturated;

            end

        end

    endgenerate

    // Pipeline controller

    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            input_reg <= 0;

            overflow <= 0;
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

                    input_reg <= scores;

                    overflow <= 0;
                    busy <= 1;
                    issue <= 0;

                end

            end else begin

                valid[0] <= (issue < 11'd1024);

                if(issue < 11'd1024) begin

                    tag0 <= issue[9:0];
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

                if(valid[3]) begin

                    if(!fits)
                        overflow <= 1;

                    if(tag3 == 10'd1023) begin

                        done <= 1;
                        busy <= 0;

                    end

                end

            end

        end

    end

endmodule