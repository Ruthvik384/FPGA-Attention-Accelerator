
`timescale 1ns / 1ps

module dot_product #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32,
    parameter VECTOR_LEN = 8
)(
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire signed [DATA_WIDTH*VECTOR_LEN-1:0] q_vector,
    input wire signed [DATA_WIDTH*VECTOR_LEN-1:0] k_vector,

    output wire signed [ACC_WIDTH-1:0] result,
    output reg result_valid,
    output wire busy
);

    // ==========================================
    // PARAMETERS
    // ==========================================

    // Architecture designed for VECTOR_LEN = 8

    localparam PROD_WIDTH = 2 * DATA_WIDTH;
    localparam SUM1_WIDTH = PROD_WIDTH + 1;
    localparam SUM2_WIDTH = PROD_WIDTH + 2;
    localparam SUM3_WIDTH = PROD_WIDTH + 3;

    // ==========================================
    // PIPELINE VALID SIGNALS
    // ==========================================

    reg valid1;
    reg valid2;
    reg valid3;

    // ==========================================
    // STAGE 1: EIGHT PARALLEL MULTIPLIERS
    // ==========================================

    (* use_dsp = "yes" *)
    reg signed [PROD_WIDTH-1:0] product [0:7];

    genvar lane;

    generate

        for (lane = 0; lane < 8;
             lane = lane + 1) begin : MULT_LANE

            wire signed [DATA_WIDTH-1:0] q_element;
            wire signed [DATA_WIDTH-1:0] k_element;

            assign q_element =
                q_vector[lane*DATA_WIDTH +: DATA_WIDTH];

            assign k_element =
                k_vector[lane*DATA_WIDTH +: DATA_WIDTH];

            always @(posedge clk) begin

                if (start && rst_n) begin

                    product[lane] <= q_element * k_element;

                end

            end

        end

    endgenerate

    // ==========================================
    // STAGE 2: FOUR PAIRWISE ADDERS
    // ==========================================

    reg signed [SUM1_WIDTH-1:0] sum01;
    reg signed [SUM1_WIDTH-1:0] sum23;
    reg signed [SUM1_WIDTH-1:0] sum45;
    reg signed [SUM1_WIDTH-1:0] sum67;

    always @(posedge clk) begin

        if (valid1) begin

            sum01 <= product[0] + product[1];
            sum23 <= product[2] + product[3];
            sum45 <= product[4] + product[5];
            sum67 <= product[6] + product[7];

        end

    end

    // ==========================================
    // STAGE 3: TWO PARTIAL SUM ADDERS
    // ==========================================

    reg signed [SUM2_WIDTH-1:0] sum0123;
    reg signed [SUM2_WIDTH-1:0] sum4567;

    always @(posedge clk) begin

        if (valid2) begin

            sum0123 <= sum01 + sum23;
            sum4567 <= sum45 + sum67;

        end

    end

    // ==========================================
    // STAGE 4: FINAL ADDER
    // ==========================================

    reg signed [SUM3_WIDTH-1:0] final_sum;

    always @(posedge clk) begin

        if (valid3) begin

            final_sum <= sum0123 + sum4567;

        end

    end

    // ==========================================
    // CORRECTED SIGN EXTENSION
    // ==========================================

    wire signed [ACC_WIDTH-1:0] extended_result;

    // Explicitly extend the sign bit.
    // Default configuration: 19 bits to 32 bits.

    assign extended_result = {
        {(ACC_WIDTH-SUM3_WIDTH){
            final_sum[SUM3_WIDTH-1]
        }},
        final_sum
    };

    // Output is meaningful when result_valid = 1.

    assign result = result_valid ?
                    extended_result :
                    {ACC_WIDTH{1'b0}};

    // ==========================================
    // BUSY SIGNAL
    // ==========================================

    // Indicates outstanding pipeline data.
    // Does not prevent accepting new inputs.

    assign busy = valid1 | valid2 | valid3;

    // ==========================================
    // PIPELINE VALID CONTROLLER
    // ==========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            valid1       <= 1'b0;
            valid2       <= 1'b0;
            valid3       <= 1'b0;
            result_valid <= 1'b0;

        end
        else begin

            valid1       <= start;
            valid2       <= valid1;
            valid3       <= valid2;
            result_valid <= valid3;

        end

    end

endmodule
