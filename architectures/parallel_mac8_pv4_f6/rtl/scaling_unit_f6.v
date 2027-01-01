`timescale 1ns / 1ps

module scaling_unit_f6 (
    input wire clk, rst_n, start,
    input wire [1023:0] scores,
    output reg [1023:0] scaled_scores,
    output reg overflow, done, busy
);

    reg [1023:0] input_reg;

    reg [5:0] issue;
    reg [2:0] valid;

    reg [4:0] tag0, tag1, tag2;

    reg signed [31:0] score_reg;

    (* use_dsp = "yes" *)
    reg signed [32:0] product_lo;

    (* use_dsp = "yes" *)
    reg signed [31:0] product_hi;

    reg signed [47:0] product;

    wire fits = (&product[47:31]) ||
                (~|product[47:31]);

    wire [31:0] saturated =
        fits ? product[31:0] :
        (product[47] ? 32'h80000000 :
                       32'h7fffffff);

    // Pipelined scaling datapath
    always @(posedge clk) begin

        // Capture one row
        if (!busy && start)
            input_reg <= scores;

        // Select one score
        if (busy && issue < 6'd32)
            score_reg <=
                input_reg[32*issue[4:0]+:32];

        // DSP multiplication stage
        if (busy && valid[0]) begin

            product_lo <=
                $signed({1'b0,score_reg[15:0]})
                * 16'sd23170;

            product_hi <=
                $signed(score_reg[31:16])
                * 16'sd23170;

        end

        // Combine partial products
        if (busy && valid[1])
            product <=
                $signed({product_hi,16'b0}) +
                $signed({{15{product_lo[32]}},
                          product_lo});

    end

    // Output row storage
    genvar w;

    generate
        for(w=0; w<32; w=w+1) begin: WORD

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)
                    scaled_scores[32*w+:32] <= 0;

                else if(busy && valid[2] && tag2==w)
                    scaled_scores[32*w+:32]
                        <= saturated;

            end
        end
    endgenerate

    // Pipeline controller
    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            overflow <= 0;
            done <= 0;
            busy <= 0;

            issue <= 0;
            valid <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;

        end else begin

            done <= 0;

            if(!busy) begin

                valid <= 0;

                if(start) begin
                    overflow <= 0;
                    busy <= 1;
                    issue <= 0;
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

                if(valid[2]) begin

                    if(!fits)
                        overflow <= 1;

                    if(tag2 == 5'd31) begin
                        done <= 1;
                        busy <= 0;
                    end

                end
            end
        end
    end

endmodule

