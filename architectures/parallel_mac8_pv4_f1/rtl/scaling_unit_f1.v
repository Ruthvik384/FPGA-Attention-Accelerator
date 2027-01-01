`timescale 1ns / 1ps

module scaling_unit_f1 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [2047:0] scores,

    output reg [2047:0] scaled_scores,

    output reg overflow,

    output reg done,
    output reg busy

);

    // ========================================
    // INPUT AND CONTROL REGISTERS
    // ========================================

    reg [2047:0] input_reg;

    reg [6:0] issue;

    reg [3:0] valid;

    reg [5:0] tag0;
    reg [5:0] tag1;
    reg [5:0] tag2;
    reg [5:0] tag3;

    // ========================================
    // PIPELINE REGISTERS
    // ========================================

    reg [31:0] bank [0:7];

    reg signed [31:0] score_reg;

    (* use_dsp = "yes" *)
    reg signed [32:0] product_lo;

    (* use_dsp = "yes" *)
    reg signed [31:0] product_hi;

    reg signed [47:0] product;

    // ========================================
    // SATURATION LOGIC
    // ========================================

    wire fits =
        (&product[47:31]) ||
        (~|product[47:31]);

    wire [31:0] saturated =
        fits ? product[31:0] :
        (product[47] ? 32'h80000000 : 32'h7fffffff);

    // ========================================
    // STAGE 1: BANK SELECTION
    // ========================================

    genvar b;

    generate

        for (b = 0; b < 8; b = b + 1) begin: BANK

            always @(posedge clk) begin

                if (busy && issue < 7'd64) begin

                    bank[b] <= input_reg[
                        256*b + 32*issue[2:0] +: 32
                    ];

                end

            end

        end

    endgenerate

    // ========================================
    // STAGES 2, 3 AND 4
    // ========================================

    // Datapath registers do not require asynchronous
    // reset because the valid flags protect the pipeline.

    always @(posedge clk) begin

        // STAGE 2: Select required score

        if (busy && valid[0]) begin

            score_reg <= bank[tag0[5:3]];

        end

        // STAGE 3: Parallel partial multiplications

        if (busy && valid[1]) begin

            product_lo <=
                $signed({1'b0, score_reg[15:0]})
                * 16'sd23170;

            product_hi <=
                $signed(score_reg[31:16])
                * 16'sd23170;

        end

        // STAGE 4: Combine partial products

        if (busy && valid[2]) begin

            product <=

                $signed({product_hi, 16'b0})

                +

                $signed({
                    {15{product_lo[32]}},
                    product_lo
                });

        end

    end

    // ========================================
    // STAGE 5: OUTPUT STORAGE
    // ========================================

    genvar w;

    generate

        for (w = 0; w < 64; w = w + 1) begin: WORD

            always @(posedge clk or negedge rst_n) begin

                if (!rst_n) begin

                    scaled_scores[32*w+:32] <= 0;

                end

                else if (!busy && start) begin

                    scaled_scores[32*w+:32] <= 0;

                end

                else if (
                    busy &&
                    valid[3] &&
                    tag3 == w
                ) begin

                    scaled_scores[32*w+:32]
                        <= saturated;

                end

            end

        end

    endgenerate

    // ========================================
    // PIPELINE CONTROL
    // ========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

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

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    input_reg <= scores;

                    overflow <= 0;

                    busy <= 1;

                    issue <= 0;

                end

            end else begin

                // Issue one score per clock cycle

                valid[0] <= (issue < 7'd64);

                if (issue < 7'd64) begin

                    tag0 <= issue[5:0];

                    issue <= issue + 1'b1;

                end

                // Propagate pipeline tags

                valid[1] <= valid[0];

                if (valid[0])

                    tag1 <= tag0;

                valid[2] <= valid[1];

                if (valid[1])

                    tag2 <= tag1;

                valid[3] <= valid[2];

                if (valid[2])

                    tag3 <= tag2;

                // Final result completion

                if (valid[3]) begin

                    if (!fits)

                        overflow <= 1;

                    if (tag3 == 6'd63) begin

                        done <= 1;

                        busy <= 0;

                    end

                end

            end

        end

    end

endmodule