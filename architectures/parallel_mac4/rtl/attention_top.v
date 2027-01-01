
`timescale 1ns / 1ps

module attention_top (
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [255:0] Q,
    input wire [255:0] K,
    input wire [255:0] V,

    output wire [511:0] O,
    output reg done,
    output wire busy
);

    localparam IDLE         = 4'd0;
    localparam MATRIX_START = 4'd1;
    localparam MATRIX_WAIT  = 4'd2;
    localparam SCALE_SEND   = 4'd3;
    localparam SCALE_WAIT   = 4'd4;
    localparam SOFT_SEND    = 4'd5;
    localparam SOFT_WAIT    = 4'd6;
    localparam VALUE_START  = 4'd7;
    localparam VALUE_WAIT   = 4'd8;
    localparam FINISH       = 4'd9;

    reg [3:0] state;

    wire [511:0] score_matrix;
    wire matrix_done;
    wire matrix_busy;

    reg [511:0] scaled_matrix;
    reg [271:0] probability_matrix;

    reg [3:0] scale_index;
    reg [1:0] soft_row;

    reg matrix_start;
    reg scale_valid_in;
    reg soft_valid_in;
    reg value_start;

    wire signed [31:0] scaled_out;
    wire scale_valid_out;

    wire [16:0] p0, p1, p2, p3;
    wire soft_valid_out;

    wire value_done;
    wire value_busy;

    assign busy = (state != IDLE);

    // -------------------------------------
    // Stage 1: Q * K transpose
    // -------------------------------------

    matrix_multiplier u_matrix (
        .clk(clk),
        .rst_n(rst_n),
        .start(matrix_start),
        .Q(Q),
        .K(K),
        .S(score_matrix),
        .done(matrix_done),
        .busy(matrix_busy)
    );

    // -------------------------------------
    // Stage 2: Scaling
    // -------------------------------------

    scaling_unit u_scaling (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(scale_valid_in),
        .score_in(score_matrix[scale_index*32 +: 32]),
        .scaled_out(scaled_out),
        .valid_out(scale_valid_out)
    );

    // -------------------------------------
    // Stage 3: Sequential Softmax
    // -------------------------------------

    softmax_unit u_softmax (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(soft_valid_in),

        .x0(scaled_matrix[(soft_row*4+0)*32 +: 32]),
        .x1(scaled_matrix[(soft_row*4+1)*32 +: 32]),
        .x2(scaled_matrix[(soft_row*4+2)*32 +: 32]),
        .x3(scaled_matrix[(soft_row*4+3)*32 +: 32]),

        .p0(p0),
        .p1(p1),
        .p2(p2),
        .p3(p3),

        .valid_out(soft_valid_out)
    );

    // -------------------------------------
    // Stage 4: Attention * V
    // -------------------------------------

    attention_value_multiplier u_value (
        .clk(clk),
        .rst_n(rst_n),
        .start(value_start),
        .P(probability_matrix),
        .V(V),
        .O(O),
        .done(value_done),
        .busy(value_busy)
    );

    // -------------------------------------
    // Main FSM
    // -------------------------------------

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin
            state <= IDLE;
            done <= 0;

            matrix_start <= 0;
            scale_valid_in <= 0;
            soft_valid_in <= 0;
            value_start <= 0;

            scale_index <= 0;
            soft_row <= 0;

            scaled_matrix <= 0;
            probability_matrix <= 0;
        end

        else begin

            done <= 0;
            matrix_start <= 0;
            scale_valid_in <= 0;
            soft_valid_in <= 0;
            value_start <= 0;

            case (state)

                IDLE: begin
                    if (start) begin
                        scale_index <= 0;
                        soft_row <= 0;

                        scaled_matrix <= 0;
                        probability_matrix <= 0;

                        state <= MATRIX_START;
                    end
                end

                MATRIX_START: begin
                    matrix_start <= 1;
                    state <= MATRIX_WAIT;
                end

                MATRIX_WAIT: begin
                    if (matrix_done) begin
                        scale_index <= 0;
                        state <= SCALE_SEND;
                    end
                end

                SCALE_SEND: begin
                    scale_valid_in <= 1;
                    state <= SCALE_WAIT;
                end

                SCALE_WAIT: begin
                    if (scale_valid_out) begin

                        scaled_matrix[scale_index*32 +: 32]
                            <= scaled_out;

                        if (scale_index == 4'd15) begin
                            soft_row <= 0;
                            state <= SOFT_SEND;
                        end
                        else begin
                            scale_index <= scale_index + 1'b1;
                            state <= SCALE_SEND;
                        end
                    end
                end

                SOFT_SEND: begin
                    soft_valid_in <= 1;
                    state <= SOFT_WAIT;
                end

                SOFT_WAIT: begin
                    if (soft_valid_out) begin

                        probability_matrix[
                            (soft_row*4+0)*17 +: 17
                        ] <= p0;

                        probability_matrix[
                            (soft_row*4+1)*17 +: 17
                        ] <= p1;

                        probability_matrix[
                            (soft_row*4+2)*17 +: 17
                        ] <= p2;

                        probability_matrix[
                            (soft_row*4+3)*17 +: 17
                        ] <= p3;

                        if (soft_row == 2'd3) begin
                            state <= VALUE_START;
                        end
                        else begin
                            soft_row <= soft_row + 1'b1;
                            state <= SOFT_SEND;
                        end
                    end
                end

                VALUE_START: begin
                    value_start <= 1;
                    state <= VALUE_WAIT;
                end

                VALUE_WAIT: begin
                    if (value_done)
                        state <= FINISH;
                end

                FINISH: begin
                    done <= 1;
                    state <= IDLE;
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule
