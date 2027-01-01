`timescale 1ns / 1ps

module scaling_unit_f2 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [8191:0] scores,

    output reg [8191:0] scaled_scores,

    output reg overflow,
    output reg done,
    output reg busy

);

    // =========================================
    // INPUT STORAGE AND PIPELINE CONTROL
    // =========================================

    reg [8191:0] input_reg;

    reg [8:0] issue;

    reg [3:0] valid;

    reg [7:0] tag0;
    reg [7:0] tag1;
    reg [7:0] tag2;
    reg [7:0] tag3;

    // =========================================
    // REGISTER BANKS
    // =========================================

    reg [31:0] bank [0:15];

    reg signed [31:0] score_reg;

    // =========================================
    // DSP-BASED SPLIT MULTIPLICATION
    // =========================================

    (* use_dsp = "yes" *)
    reg signed [32:0] product_lo;

    (* use_dsp = "yes" *)
    reg signed [31:0] product_hi;

    reg signed [47:0] product;

    // =========================================
    // OVERFLOW AND SATURATION
    // =========================================

    wire fits =
        (&product[47:31]) ||
        (~|product[47:31]);

    wire [31:0] saturated =

        fits ? product[31:0] :

        (product[47] ?
            32'h80000000 :
            32'h7fffffff);

    // =========================================
    // PIPELINE STAGE 1
    // BANK SELECTION
    // =========================================

    genvar b;

    generate

        for (b = 0; b < 16; b = b + 1)
        begin : BANK

            always @(posedge clk) begin

                if (busy && issue < 9'd256)

                    bank[b] <= input_reg[
                        512*b + 32*issue[3:0] +: 32
                    ];

            end

        end

    endgenerate

    // =========================================
    // PIPELINED SCALING DATAPATH
    // =========================================

    always @(posedge clk) begin

        // Stage 2: Select bank.

        if (busy && valid[0])

            score_reg <= bank[tag0[7:4]];

        // Stage 3: Split multiplication.

        if (busy && valid[1]) begin

            product_lo <=

                $signed({1'b0, score_reg[15:0]})

                * 16'sd23170;

            product_hi <=

                $signed(score_reg[31:16])

                * 16'sd23170;

        end

        // Stage 4: Recombine partial products.

        if (busy && valid[2])

            product <=

                $signed({product_hi, 16'b0})

                +

                $signed({
                    {15{product_lo[32]}},
                    product_lo
                });

    end

    // =========================================
    // OUTPUT STORAGE
    // =========================================

    genvar w;

    generate

        for (w = 0; w < 256; w = w + 1)
        begin : WORD

            always @(posedge clk or negedge rst_n)
            begin

                if (!rst_n)

                    scaled_scores[32*w +: 32] <= 0;

                else if (!busy && start)

                    scaled_scores[32*w +: 32] <= 0;

                else if (
                    busy &&
                    valid[3] &&
                    tag3 == w
                )

                    scaled_scores[32*w +: 32]
                        <= saturated;

            end

        end

    endgenerate

    // =========================================
    // PIPELINE CONTROLLER
    // =========================================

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

        end

        else begin

            done <= 0;

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    input_reg <= scores;

                    overflow <= 0;

                    busy <= 1;

                    issue <= 0;

                end

            end

            else begin

                // Issue scaling operation.

                valid[0] <= (issue < 9'd256);

                if (issue < 9'd256) begin

                    tag0 <= issue[7:0];

                    issue <= issue + 1'b1;

                end

                // Propagate pipeline tags.

                valid[1] <= valid[0];

                if (valid[0])

                    tag1 <= tag0;

                valid[2] <= valid[1];

                if (valid[1])

                    tag2 <= tag1;

                valid[3] <= valid[2];

                if (valid[2])

                    tag3 <= tag2;

                // Output and overflow handling.

                if (valid[3]) begin

                    if (!fits)

                        overflow <= 1;

                    if (tag3 == 8'd255) begin

                        done <= 1;

                        busy <= 0;

                    end

                end

            end

        end

    end

endmodule