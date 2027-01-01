`timescale 1ns / 1ps

module attention_top_f4 (

    input wire clk, rst_n, start,
    input wire [2047:0] Q, K, V,

    output reg [4095:0] O,

    output reg done,
    output wire busy,
    output reg overflow,

    // Row-level verification signals
    output wire [4:0] row_index,
    output wire row_valid,

    output wire [1023:0] row_scores,
    output wire [1023:0] row_scaled_scores,
    output wire [543:0] row_probs,
    output wire [127:0] row_output

);

    // FSM states
    localparam IDLE         = 0,
               MATRIX_START = 1,
               MATRIX_WAIT  = 2,
               SCALE_START  = 3,
               SCALE_WAIT   = 4,
               SOFT_START   = 5,
               SOFT_WAIT    = 6,
               VALUE_START  = 7,
               VALUE_WAIT   = 8;

    reg [3:0] state;

    reg [4:0] row;

    // Input matrix storage
    reg [2047:0] q_reg;
    reg [2047:0] k_reg;
    reg [2047:0] v_reg;

    // Module handshake signals
    wire matrix_done;
    wire scale_done;
    wire soft_done;
    wire value_done;

    wire scale_overflow;

    assign busy = (state != IDLE);

    assign row_index = row;

    assign row_valid =
        (state == VALUE_WAIT) && value_done;

    // Row-wise MAC8 matrix multiplier
    matrix_multiplier_f4 u_matrix (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == MATRIX_START),

        .Q_row(q_reg[64*row+:64]),
        .K(k_reg),

        .scores(row_scores),

        .done(matrix_done),
        .busy()

    );

    // Row-wise scaling unit
    scaling_unit_f4 u_scale (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == SCALE_START),

        .scores(row_scores),
        .scaled_scores(row_scaled_scores),

        .overflow(scale_overflow),

        .done(scale_done),
        .busy()

    );

    // 32-token softmax
    softmax_unit_f4 u_softmax (

        .clk(clk),
        .rst_n(rst_n),

        .valid_in(state == SOFT_START),

        .scores(row_scaled_scores),
        .probs(row_probs),

        .valid_out(soft_done),
        .busy()

    );

    // Row-wise PV4 multiplier
    attention_value_multiplier_f4 u_value (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == VALUE_START),

        .P(row_probs),
        .V(v_reg),

        .O(row_output),

        .done(value_done),
        .busy()

    );

    // Capture complete input matrices
    always @(posedge clk) begin

        if(state == IDLE && start) begin

            q_reg <= Q;
            k_reg <= K;
            v_reg <= V;

        end

    end

    // Store completed output rows
    // No full intermediate score/probability matrices
    genvar r;

    generate

        for(r=0; r<32; r=r+1) begin: OUT_ROW

            always @(posedge clk or negedge rst_n)
            begin

                if(!rst_n)

                    O[128*r+:128] <= 0;

                else if(row_valid && row==r)

                    O[128*r+:128] <= row_output;

            end

        end

    endgenerate

    // Main row-streaming FSM
    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            state <= IDLE;

            row <= 0;
            done <= 0;
            overflow <= 0;

        end else begin

            done <= 0;

            case(state)

                IDLE: begin

                    if(start) begin

                        row <= 0;
                        overflow <= 0;

                        state <= MATRIX_START;

                    end

                end

                MATRIX_START: begin

                    state <= MATRIX_WAIT;

                end

                MATRIX_WAIT: begin

                    if(matrix_done)

                        state <= SCALE_START;

                end

                SCALE_START: begin

                    state <= SCALE_WAIT;

                end

                SCALE_WAIT: begin

                    if(scale_done) begin

                        // Sticky transaction overflow
                        overflow <=
                            overflow | scale_overflow;

                        state <= SOFT_START;

                    end

                end

                SOFT_START: begin

                    state <= SOFT_WAIT;

                end

                SOFT_WAIT: begin

                    if(soft_done)

                        state <= VALUE_START;

                end

                VALUE_START: begin

                    state <= VALUE_WAIT;

                end

                VALUE_WAIT: begin

                    if(value_done) begin

                        if(row == 5'd31) begin

                            done <= 1;

                            state <= IDLE;

                        end else begin

                            row <= row + 1'b1;

                            state <= MATRIX_START;

                        end

                    end

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule