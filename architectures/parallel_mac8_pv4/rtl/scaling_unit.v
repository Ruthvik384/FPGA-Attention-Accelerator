
`timescale 1ns / 1ps

module scaling_unit #(
    parameter IN_WIDTH    = 32,
    parameter OUT_WIDTH   = 32,
    parameter COEFF_WIDTH = 16,

    parameter signed [COEFF_WIDTH-1:0]
        SCALE_COEFF = 16'sd23170
)(
    input wire clk,
    input wire rst_n,
    input wire valid_in,

    input wire signed [IN_WIDTH-1:0] score_in,

    output reg signed [OUT_WIDTH-1:0] scaled_out,
    output reg valid_out
);

    localparam PRODUCT_WIDTH = IN_WIDTH + COEFF_WIDTH;

    // =========================================
    // Stage 1: Input registration
    // =========================================

    reg signed [IN_WIDTH-1:0] score_reg;
    reg valid_stage1;

    // =========================================
    // Stage 2: DSP-based multiplication
    // =========================================

    (* use_dsp = "yes" *)
    reg signed [PRODUCT_WIDTH-1:0] product_reg;

    reg valid_stage2;

    // =========================================
    // Stage 3: Saturation
    // =========================================

    localparam signed [PRODUCT_WIDTH-1:0] MAX_VALUE =
        {{(PRODUCT_WIDTH-OUT_WIDTH){1'b0}},
          1'b0, {(OUT_WIDTH-1){1'b1}}};

    localparam signed [PRODUCT_WIDTH-1:0] MIN_VALUE =
        {{(PRODUCT_WIDTH-OUT_WIDTH){1'b1}},
          1'b1, {(OUT_WIDTH-1){1'b0}}};

    wire signed [OUT_WIDTH-1:0] saturated;

    assign saturated =
        (product_reg > MAX_VALUE) ?
            {1'b0, {(OUT_WIDTH-1){1'b1}}} :

        (product_reg < MIN_VALUE) ?
            {1'b1, {(OUT_WIDTH-1){1'b0}}} :

        product_reg[OUT_WIDTH-1:0];

    // =========================================
    // Valid signal pipeline
    // =========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_stage1 <= 1'b0;
            valid_stage2 <= 1'b0;
            valid_out    <= 1'b0;
        end
        else begin
            valid_stage1 <= valid_in;
            valid_stage2 <= valid_stage1;
            valid_out    <= valid_stage2;
        end
    end

    // =========================================
    // Stage 1: Capture input
    // =========================================

    always @(posedge clk) begin
        if (rst_n && valid_in)
            score_reg <= score_in;
    end

    // =========================================
    // Stage 2: Multiply and register
    // =========================================

    always @(posedge clk) begin
        if (rst_n && valid_stage1)
            product_reg <= score_reg * SCALE_COEFF;
    end

    // =========================================
    // Stage 3: Register saturated output
    // =========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            scaled_out <= 0;
        else if (valid_stage2)
            scaled_out <= saturated;
    end

endmodule
