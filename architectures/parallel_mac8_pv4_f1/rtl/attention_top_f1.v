`timescale 1ns / 1ps

module attention_top_f1 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [511:0] Q,
    input wire [511:0] K,
    input wire [511:0] V,

    output wire [1023:0] O,

    output reg done,
    output wire busy,
    output wire overflow,

    output wire [2047:0] scores,
    output wire [2047:0] scaled_scores,
    output reg [1087:0] P

);

    // ========================================
    // FSM STATES
    // ========================================

    localparam IDLE        = 0,
               MATRIX_WAIT = 1,
               SCALE_START = 2,
               SCALE_WAIT  = 3,
               SOFT_START  = 4,
               SOFT_WAIT   = 5,
               VALUE_START = 6,
               VALUE_WAIT  = 7;

    reg [2:0] state;

    reg [2:0] row;

    reg [511:0] v_reg;

    // ========================================
    // INTERNAL SIGNALS
    // ========================================

    wire matrix_done;
    wire scale_done;
    wire soft_done;
    wire value_done;

    wire [135:0] row_probs;

    wire scale_overflow;

    reg overflow_reg;

    assign busy = (state != IDLE);

    assign overflow = overflow_reg;

    // ========================================
    // STAGE 1: MAC8 MATRIX MULTIPLIER
    // ========================================

    matrix_multiplier_f1 u_matrix (

        .clk(clk),
        .rst_n(rst_n),

        .start((state == IDLE) && start),

        .Q(Q),
        .K(K),

        .scores(scores),

        .done(matrix_done),
        .busy()

    );

    // ========================================
    // STAGE 2: SCALING UNIT
    // ========================================

    scaling_unit_f1 u_scale (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == SCALE_START),

        .scores(scores),
        .scaled_scores(scaled_scores),

        .overflow(scale_overflow),

        .done(scale_done),
        .busy()

    );

    // ========================================
    // STAGE 3: EIGHT-TOKEN SOFTMAX
    // ========================================

    softmax_unit_f1 u_softmax (

        .clk(clk),
        .rst_n(rst_n),

        .valid_in(state == SOFT_START),

        .scores(scaled_scores[256*row+:256]),

        .probs(row_probs),

        .valid_out(soft_done),
        .busy()

    );

    // ========================================
    // STAGE 4: PV4 VALUE MULTIPLIER
    // ========================================

    attention_value_multiplier_f1 u_value (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == VALUE_START),

        .P(P),
        .V(v_reg),

        .O(O),

        .done(value_done),
        .busy()

    );

    // ========================================
    // MAIN CONTROL FSM
    // ========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state <= IDLE;

            row <= 0;

            v_reg <= 0;

            P <= 0;

            done <= 0;

            overflow_reg <= 0;

        end else begin

            done <= 0;

            case (state)

                IDLE: begin

                    if (start) begin

                        v_reg <= V;

                        P <= 0;

                        row <= 0;

                        overflow_reg <= 0;

                        state <= MATRIX_WAIT;

                    end

                end

                MATRIX_WAIT: begin

                    if (matrix_done)
                        state <= SCALE_START;

                end

                SCALE_START: begin

                    state <= SCALE_WAIT;

                end

                SCALE_WAIT: begin

                    if (scale_done) begin

                        overflow_reg <= scale_overflow;

                        state <= SOFT_START;

                    end

                end

                SOFT_START: begin

                    state <= SOFT_WAIT;

                end

                SOFT_WAIT: begin

                    if (soft_done) begin

                        P[136*row+:136] <= row_probs;

                        if (row == 3'd7) begin

                            state <= VALUE_START;

                        end else begin

                            row <= row + 1'b1;

                            state <= SOFT_START;

                        end

                    end

                end

                VALUE_START: begin

                    state <= VALUE_WAIT;

                end

                VALUE_WAIT: begin

                    if (value_done) begin

                        done <= 1;

                        state <= IDLE;

                    end

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule