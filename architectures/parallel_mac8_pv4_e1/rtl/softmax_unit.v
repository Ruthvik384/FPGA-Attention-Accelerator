`timescale 1ns / 1ps

module softmax_unit (
    input wire clk,
    input wire rst_n,
    input wire valid_in,

    input wire signed [31:0] x0,
    input wire signed [31:0] x1,
    input wire signed [31:0] x2,
    input wire signed [31:0] x3,

    output reg [16:0] p0,
    output reg [16:0] p1,
    output reg [16:0] p2,
    output reg [16:0] p3,
    output reg valid_out
);

    // FSM states
    localparam IDLE      = 3'd0;
    localparam MAX_PAIR  = 3'd1;
    localparam MAX_FINAL = 3'd2;
    localparam MAKE_IDX  = 3'd3;
    localparam READ_LUT  = 3'd4;
    localparam DIV_INIT  = 3'd5;
    localparam DIV_RUN   = 3'd6;
    localparam FINISH    = 3'd7;

    reg [2:0] state;

    // Input registers
    reg signed [31:0] a0, a1, a2, a3;

    // Pipelined maximum detection
    reg signed [31:0] max01;
    reg signed [31:0] max23;
    reg signed [31:0] maximum;

    // LUT indices
    reg [7:0] idx0, idx1, idx2, idx3;

    // LUT outputs
    wire [16:0] lut0, lut1, lut2, lut3;

    // Registered exponentials
    reg [16:0] e0, e1, e2, e3;

    reg [18:0] denominator;

    // Division registers
    reg [19:0] rem0, rem1, rem2, rem3;
    reg [16:0] q0, q1, q2, q3;

    reg [3:0] div_count;

    // ==========================================
    // LUT INDEX GENERATION
    // ==========================================

    function [7:0] get_index;
        input signed [32:0] diff;

        reg [32:0] magnitude;
        reg [32:0] rounded;

        begin
            if (diff >= 0)
                magnitude = 33'd0;
            else
                magnitude = -diff;

            // Q16.16 to LUT index
            // LUT step = 1/16

            rounded = (magnitude + 33'd2048) >> 12;

            if (rounded > 33'd128)
                get_index = 8'd128;
            else
                get_index = rounded[7:0];
        end
    endfunction

    // Widen subtraction to avoid overflow

    wire signed [32:0] d0 =
        $signed({a0[31], a0}) -
        $signed({maximum[31], maximum});

    wire signed [32:0] d1 =
        $signed({a1[31], a1}) -
        $signed({maximum[31], maximum});

    wire signed [32:0] d2 =
        $signed({a2[31], a2}) -
        $signed({maximum[31], maximum});

    wire signed [32:0] d3 =
        $signed({a3[31], a3}) -
        $signed({maximum[31], maximum});

    // ==========================================
    // EXPONENTIAL LOOKUP TABLES
    // ==========================================

    exp_lut exp0 (
        .index(idx0),
        .exp_value(lut0)
    );

    exp_lut exp1 (
        .index(idx1),
        .exp_value(lut1)
    );

    exp_lut exp2 (
        .index(idx2),
        .exp_value(lut2)
    );

    exp_lut exp3 (
        .index(idx3),
        .exp_value(lut3)
    );

    // Sum of exponentials

    wire [18:0] sum_exp =
        {2'b0, e0} + {2'b0, e1} +
        {2'b0, e2} + {2'b0, e3};

    // ==========================================
    // PARALLEL ITERATIVE DIVISION
    // ==========================================

    wire [19:0] shifted0 = rem0 << 1;
    wire [19:0] shifted1 = rem1 << 1;
    wire [19:0] shifted2 = rem2 << 1;
    wire [19:0] shifted3 = rem3 << 1;

    wire bit0 =
        (denominator != 0) &&
        (shifted0 >= {1'b0, denominator});

    wire bit1 =
        (denominator != 0) &&
        (shifted1 >= {1'b0, denominator});

    wire bit2 =
        (denominator != 0) &&
        (shifted2 >= {1'b0, denominator});

    wire bit3 =
        (denominator != 0) &&
        (shifted3 >= {1'b0, denominator});

    // ==========================================
    // FSM CONTROLLER
    // ==========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

            a0 <= 0;
            a1 <= 0;
            a2 <= 0;
            a3 <= 0;

            max01 <= 0;
            max23 <= 0;
            maximum <= 0;

            idx0 <= 0;
            idx1 <= 0;
            idx2 <= 0;
            idx3 <= 0;

            e0 <= 0;
            e1 <= 0;
            e2 <= 0;
            e3 <= 0;

            denominator <= 0;

            rem0 <= 0;
            rem1 <= 0;
            rem2 <= 0;
            rem3 <= 0;

            q0 <= 0;
            q1 <= 0;
            q2 <= 0;
            q3 <= 0;

            p0 <= 0;
            p1 <= 0;
            p2 <= 0;
            p3 <= 0;

            div_count <= 0;
            valid_out <= 0;

        end
        else begin

            valid_out <= 0;

            case (state)

                // Capture inputs

                IDLE: begin

                    if (valid_in) begin

                        a0 <= x0;
                        a1 <= x1;
                        a2 <= x2;
                        a3 <= x3;

                        state <= MAX_PAIR;

                    end

                end

                // ==================================
                // PIPELINE STAGE 1
                // ==================================

                MAX_PAIR: begin

                    max01 <= (a0 > a1) ? a0 : a1;

                    max23 <= (a2 > a3) ? a2 : a3;

                    state <= MAX_FINAL;

                end

                // ==================================
                // PIPELINE STAGE 2
                // ==================================

                MAX_FINAL: begin

                    maximum <=
                        (max01 > max23) ?
                        max01 : max23;

                    state <= MAKE_IDX;

                end

                // Generate exponential LUT addresses

                MAKE_IDX: begin

                    idx0 <= get_index(d0);
                    idx1 <= get_index(d1);
                    idx2 <= get_index(d2);
                    idx3 <= get_index(d3);

                    state <= READ_LUT;

                end

                // Register exponential outputs

                READ_LUT: begin

                    e0 <= lut0;
                    e1 <= lut1;
                    e2 <= lut2;
                    e3 <= lut3;

                    state <= DIV_INIT;

                end

                // Initialize fractional division

                DIV_INIT: begin

                    denominator <= sum_exp;

                    if (sum_exp != 0) begin

                        // Initialize integer bit
                        // before 16 fractional shifts

                        q0 <= ({2'b0,e0} == sum_exp) ?
                              17'd1 : 17'd0;

                        q1 <= ({2'b0,e1} == sum_exp) ?
                              17'd1 : 17'd0;

                        q2 <= ({2'b0,e2} == sum_exp) ?
                              17'd1 : 17'd0;

                        q3 <= ({2'b0,e3} == sum_exp) ?
                              17'd1 : 17'd0;

                        rem0 <= ({2'b0,e0} == sum_exp) ?
                                20'd0 : {3'b0,e0};

                        rem1 <= ({2'b0,e1} == sum_exp) ?
                                20'd0 : {3'b0,e1};

                        rem2 <= ({2'b0,e2} == sum_exp) ?
                                20'd0 : {3'b0,e2};

                        rem3 <= ({2'b0,e3} == sum_exp) ?
                                20'd0 : {3'b0,e3};

                    end
                    else begin

                        q0 <= 0;
                        q1 <= 0;
                        q2 <= 0;
                        q3 <= 0;

                        rem0 <= 0;
                        rem1 <= 0;
                        rem2 <= 0;
                        rem3 <= 0;

                    end

                    div_count <= 0;

                    state <= DIV_RUN;

                end

                // 16 fractional binary division cycles

                DIV_RUN: begin

                    rem0 <= bit0 ?
                        shifted0 - {1'b0, denominator} :
                        shifted0;

                    rem1 <= bit1 ?
                        shifted1 - {1'b0, denominator} :
                        shifted1;

                    rem2 <= bit2 ?
                        shifted2 - {1'b0, denominator} :
                        shifted2;

                    rem3 <= bit3 ?
                        shifted3 - {1'b0, denominator} :
                        shifted3;

                    q0 <= {q0[15:0], bit0};
                    q1 <= {q1[15:0], bit1};
                    q2 <= {q2[15:0], bit2};
                    q3 <= {q3[15:0], bit3};

                    if (div_count == 15) begin

                        state <= FINISH;

                    end
                    else begin

                        div_count <= div_count + 1'b1;

                    end

                end

                // Output probabilities

                FINISH: begin

                    p0 <= q0;
                    p1 <= q1;
                    p2 <= q2;
                    p3 <= q3;

                    valid_out <= 1'b1;

                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule