`timescale 1ns / 1ps

module attention_top_f3 (
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [2047:0] Q,
    input wire [2047:0] K,
    input wire [2047:0] V,

    output wire [4095:0] O,

    output reg done,
    output wire busy,
    output wire overflow,

    output wire [32767:0] scores,
    output wire [32767:0] scaled_scores,
    output reg [17407:0] P
);

    // Controller states

    localparam IDLE        = 0,
               MATRIX_WAIT = 1,
               SCALE_START = 2,
               SCALE_WAIT  = 3,
               SOFT_START  = 4,
               SOFT_WAIT   = 5,
               VALUE_START = 6,
               VALUE_WAIT  = 7;

    reg [2:0] state;

    // Select one of 32 rows

    reg [4:0] row;

    // Store value matrix during execution

    reg [2047:0] v_reg;

    wire matrix_done;
    wire scale_done;
    wire soft_done;
    wire value_done;

    wire [543:0] row_probs;
    wire [1023:0] soft_scores;

    wire scale_overflow;

    reg overflow_reg;

    assign busy = (state != IDLE);

    assign overflow = overflow_reg;

    // ==============================================
    // One-hot row selection for softmax
    // ==============================================

    assign soft_scores =
        ({1024{row==5'd0}}  & scaled_scores[0+:1024]) |
        ({1024{row==5'd1}}  & scaled_scores[1024+:1024]) |
        ({1024{row==5'd2}}  & scaled_scores[2048+:1024]) |
        ({1024{row==5'd3}}  & scaled_scores[3072+:1024]) |
        ({1024{row==5'd4}}  & scaled_scores[4096+:1024]) |
        ({1024{row==5'd5}}  & scaled_scores[5120+:1024]) |
        ({1024{row==5'd6}}  & scaled_scores[6144+:1024]) |
        ({1024{row==5'd7}}  & scaled_scores[7168+:1024]) |
        ({1024{row==5'd8}}  & scaled_scores[8192+:1024]) |
        ({1024{row==5'd9}}  & scaled_scores[9216+:1024]) |
        ({1024{row==5'd10}} & scaled_scores[10240+:1024]) |
        ({1024{row==5'd11}} & scaled_scores[11264+:1024]) |
        ({1024{row==5'd12}} & scaled_scores[12288+:1024]) |
        ({1024{row==5'd13}} & scaled_scores[13312+:1024]) |
        ({1024{row==5'd14}} & scaled_scores[14336+:1024]) |
        ({1024{row==5'd15}} & scaled_scores[15360+:1024]) |
        ({1024{row==5'd16}} & scaled_scores[16384+:1024]) |
        ({1024{row==5'd17}} & scaled_scores[17408+:1024]) |
        ({1024{row==5'd18}} & scaled_scores[18432+:1024]) |
        ({1024{row==5'd19}} & scaled_scores[19456+:1024]) |
        ({1024{row==5'd20}} & scaled_scores[20480+:1024]) |
        ({1024{row==5'd21}} & scaled_scores[21504+:1024]) |
        ({1024{row==5'd22}} & scaled_scores[22528+:1024]) |
        ({1024{row==5'd23}} & scaled_scores[23552+:1024]) |
        ({1024{row==5'd24}} & scaled_scores[24576+:1024]) |
        ({1024{row==5'd25}} & scaled_scores[25600+:1024]) |
        ({1024{row==5'd26}} & scaled_scores[26624+:1024]) |
        ({1024{row==5'd27}} & scaled_scores[27648+:1024]) |
        ({1024{row==5'd28}} & scaled_scores[28672+:1024]) |
        ({1024{row==5'd29}} & scaled_scores[29696+:1024]) |
        ({1024{row==5'd30}} & scaled_scores[30720+:1024]) |
        ({1024{row==5'd31}} & scaled_scores[31744+:1024]);

    // ==============================================
    // Stage 1: Q x K transpose
    // ==============================================

    matrix_multiplier_f3 u_matrix (
        .clk(clk),
        .rst_n(rst_n),
        .start((state == IDLE) && start),
        .Q(Q),
        .K(K),
        .scores(scores),
        .done(matrix_done),
        .busy()
    );

    // ==============================================
    // Stage 2: Scaling
    // ==============================================

    scaling_unit_f3 u_scale (
        .clk(clk),
        .rst_n(rst_n),
        .start(state == SCALE_START),
        .scores(scores),
        .scaled_scores(scaled_scores),
        .overflow(scale_overflow),
        .done(scale_done),
        .busy()
    );

    // ==============================================
    // Stage 3: Row-wise softmax
    // ==============================================

    softmax_unit_f3 u_softmax (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(state == SOFT_START),
        .scores(soft_scores),
        .probs(row_probs),
        .valid_out(soft_done),
        .busy()
    );

    // ==============================================
    // Stage 4: P x V
    // ==============================================

    attention_value_multiplier_f3 u_value (
        .clk(clk),
        .rst_n(rst_n),
        .start(state == VALUE_START),
        .P(P),
        .V(v_reg),
        .O(O),
        .done(value_done),
        .busy()
    );

    // ==============================================
    // Probability matrix storage
    // ==============================================

    genvar r;

    generate

        for(r=0;r<32;r=r+1) begin: P_ROW

            always @(posedge clk or negedge rst_n) begin

                if(!rst_n)

                    P[544*r+:544] <= 0;

                else if(state == IDLE && start)

                    P[544*r+:544] <= 0;

                else if(state == SOFT_WAIT &&
                        soft_done && row == r)

                    P[544*r+:544] <= row_probs;

            end

        end

    endgenerate

    // ==============================================
    // Main FSM controller
    // ==============================================

    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

            state <= IDLE;
            row <= 0;
            v_reg <= 0;

            done <= 0;
            overflow_reg <= 0;

        end else begin

            done <= 0;

            case(state)

                IDLE: begin

                    if(start) begin

                        v_reg <= V;
                        row <= 0;

                        overflow_reg <= 0;

                        state <= MATRIX_WAIT;

                    end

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

                        overflow_reg <= scale_overflow;

                        state <= SOFT_START;

                    end

                end

                SOFT_START: begin

                    state <= SOFT_WAIT;

                end

                SOFT_WAIT: begin

                    if(soft_done) begin

                        if(row == 5'd31) begin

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

                    if(value_done) begin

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