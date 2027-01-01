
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

    // Number of parallel MAC lanes
    localparam NUM_MACS = 4;

    // Number of groups required
    localparam NUM_GROUPS =
        (VECTOR_LEN + NUM_MACS - 1) / NUM_MACS;

    localparam GROUP_WIDTH =
        (NUM_GROUPS > 1) ? $clog2(NUM_GROUPS) : 1;

    // FSM states
    localparam IDLE     = 3'd0;
    localparam CLEAR    = 3'd1;
    localparam MAC      = 3'd2;
    localparam REDUCE_1 = 3'd3;
    localparam REDUCE_2 = 3'd4;
    localparam DONE     = 3'd5;

    reg [2:0] state;

    reg [GROUP_WIDTH-1:0] group_index;

    // Four signed partial accumulators
    wire signed [ACC_WIDTH-1:0] acc_out [0:NUM_MACS-1];

    // Registered reduction stages
    reg signed [ACC_WIDTH-1:0] sum01;
    reg signed [ACC_WIDTH-1:0] sum23;

    reg signed [ACC_WIDTH-1:0] result_reg;

    wire mac_enable = (state == MAC);
    wire mac_clear  = (state == CLEAR);

    assign busy = (state != IDLE);
    assign result = result_reg;

    // ==========================================
    // FOUR PARALLEL MAC UNITS
    // ==========================================

    genvar lane;

    generate

        for (lane = 0; lane < NUM_MACS;
             lane = lane + 1) begin : MAC_LANE

            wire signed [DATA_WIDTH-1:0] q_element;
            wire signed [DATA_WIDTH-1:0] k_element;

            wire [31:0] element_index;

            assign element_index =
                group_index * NUM_MACS + lane;

            // Zero padding supports vector lengths
            // that are not multiples of four.

            assign q_element =
                (element_index < VECTOR_LEN) ?
                q_vector[element_index*DATA_WIDTH
                         +: DATA_WIDTH] :
                {DATA_WIDTH{1'b0}};

            assign k_element =
                (element_index < VECTOR_LEN) ?
                k_vector[element_index*DATA_WIDTH
                         +: DATA_WIDTH] :
                {DATA_WIDTH{1'b0}};

            mac_unit #(
                .DATA_WIDTH(DATA_WIDTH),
                .ACC_WIDTH(ACC_WIDTH)
            ) mac_inst (
                .clk(clk),
                .rst_n(rst_n),
                .enable(mac_enable),
                .clear_acc(mac_clear),
                .a(q_element),
                .b(k_element),
                .acc_out(acc_out[lane])
            );

        end

    endgenerate

    // ==========================================
    // FSM CONTROLLER
    // ==========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state        <= IDLE;
            group_index  <= 0;
            sum01        <= 0;
            sum23        <= 0;
            result_reg   <= 0;
            result_valid <= 0;

        end
        else begin

            result_valid <= 0;

            case (state)

                // Wait for a new dot product
                IDLE: begin

                    if (start) begin

                        group_index <= 0;
                        state <= CLEAR;

                    end

                end

                // Clear all four accumulators
                CLEAR: begin

                    group_index <= 0;
                    state <= MAC;

                end

                // Four products per clock cycle
                MAC: begin

                    if (group_index == NUM_GROUPS-1) begin

                        state <= REDUCE_1;

                    end
                    else begin

                        group_index <= group_index + 1'b1;

                    end

                end

                // First registered reduction stage
                REDUCE_1: begin

                    sum01 <= acc_out[0] + acc_out[1];
                    sum23 <= acc_out[2] + acc_out[3];

                    state <= REDUCE_2;

                end

                // Second registered reduction stage
                REDUCE_2: begin

                    result_reg <= sum01 + sum23;

                    state <= DONE;

                end

                // Notify the matrix multiplier
                DONE: begin

                    result_valid <= 1;
                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule
