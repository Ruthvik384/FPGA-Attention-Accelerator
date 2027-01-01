`timescale 1ns / 1ps

module attention_top_f2 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [1023:0] Q,
    input wire [1023:0] K,
    input wire [1023:0] V,

    output wire [2047:0] O,

    output reg done,
    output wire busy,
    output wire overflow,

    output wire [8191:0] scores,
    output wire [8191:0] scaled_scores,

    output reg [4351:0] P

);

    // ==========================================
    // FSM STATES
    // ==========================================

    localparam IDLE        = 0,
               MATRIX_WAIT = 1,
               SCALE_START = 2,
               SCALE_WAIT  = 3,
               SOFT_START  = 4,
               SOFT_WAIT   = 5,
               VALUE_START = 6,
               VALUE_WAIT  = 7;

    reg [2:0] state;

    reg [3:0] row;

    reg [1023:0] v_reg;

    reg overflow_reg;

    wire matrix_done;
    wire scale_done;
    wire soft_done;
    wire value_done;

    wire scale_overflow;

    wire [271:0] row_probs;

    wire [511:0] soft_scores;

    assign busy = (state != IDLE);

    assign overflow = overflow_reg;

    // ==========================================
    // OPTIMIZED ONE-HOT SCORE ROW SELECTION
    // ==========================================

    assign soft_scores =

        ({512{row == 4'd0}}  &
         scaled_scores[0+:512]) |

        ({512{row == 4'd1}}  &
         scaled_scores[512+:512]) |

        ({512{row == 4'd2}}  &
         scaled_scores[1024+:512]) |

        ({512{row == 4'd3}}  &
         scaled_scores[1536+:512]) |

        ({512{row == 4'd4}}  &
         scaled_scores[2048+:512]) |

        ({512{row == 4'd5}}  &
         scaled_scores[2560+:512]) |

        ({512{row == 4'd6}}  &
         scaled_scores[3072+:512]) |

        ({512{row == 4'd7}}  &
         scaled_scores[3584+:512]) |

        ({512{row == 4'd8}}  &
         scaled_scores[4096+:512]) |

        ({512{row == 4'd9}}  &
         scaled_scores[4608+:512]) |

        ({512{row == 4'd10}} &
         scaled_scores[5120+:512]) |

        ({512{row == 4'd11}} &
         scaled_scores[5632+:512]) |

        ({512{row == 4'd12}} &
         scaled_scores[6144+:512]) |

        ({512{row == 4'd13}} &
         scaled_scores[6656+:512]) |

        ({512{row == 4'd14}} &
         scaled_scores[7168+:512]) |

        ({512{row == 4'd15}} &
         scaled_scores[7680+:512]);

    // ==========================================
    // MATRIX MULTIPLIER MAC8
    // ==========================================

    matrix_multiplier_f2 u_matrix (

        .clk(clk),
        .rst_n(rst_n),

        .start((state == IDLE) && start),

        .Q(Q),
        .K(K),

        .scores(scores),

        .done(matrix_done),
        .busy()

    );

    // ==========================================
    // SCALING UNIT
    // ==========================================

    scaling_unit_f2 u_scale (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == SCALE_START),

        .scores(scores),

        .scaled_scores(scaled_scores),

        .overflow(scale_overflow),

        .done(scale_done),
        .busy()

    );

    // ==========================================
    // OPTIMIZED SOFTMAX
    // ==========================================

    softmax_unit_f2 u_softmax (

        .clk(clk),
        .rst_n(rst_n),

        .valid_in(state == SOFT_START),

        .scores(soft_scores),

        .probs(row_probs),

        .valid_out(soft_done),
        .busy()

    );

    // ==========================================
    // ATTENTION VALUE MULTIPLIER PV4
    // ==========================================

    attention_value_multiplier_f2 u_value (

        .clk(clk),
        .rst_n(rst_n),

        .start(state == VALUE_START),

        .P(P),
        .V(v_reg),

        .O(O),

        .done(value_done),
        .busy()

    );

    // ==========================================
    // OPTIMIZED PROBABILITY REGISTER BANKS
    // ==========================================

    genvar r;

    generate

        for (r=0; r<16; r=r+1)
        begin: P_ROW

            always @(posedge clk or negedge rst_n)
            begin

                if (!rst_n)
                    P[272*r+:272] <= 0;

                else if (state == IDLE && start)
                    P[272*r+:272] <= 0;

                else if (
                    state == SOFT_WAIT &&
                    soft_done &&
                    row == r
                )
                    P[272*r+:272] <= row_probs;

            end

        end

    endgenerate

    // ==========================================
    // MAIN ATTENTION CONTROL FSM
    // ==========================================

    always @(posedge clk or negedge rst_n)
    begin

        if (!rst_n)
        begin

            state <= IDLE;

            row <= 0;

            v_reg <= 0;

            done <= 0;

            overflow_reg <= 0;

        end

        else
        begin

            done <= 0;

            case (state)

                // ------------------------------
                IDLE:
                begin

                    if (start)
                    begin

                        v_reg <= V;

                        row <= 0;

                        overflow_reg <= 0;

                        state <= MATRIX_WAIT;

                    end

                end

                // ------------------------------
                MATRIX_WAIT:
                begin

                    if (matrix_done)
                        state <= SCALE_START;

                end

                // ------------------------------
                SCALE_START:
                begin

                    state <= SCALE_WAIT;

                end

                // ------------------------------
                SCALE_WAIT:
                begin

                    if (scale_done)
                    begin

                        overflow_reg <= scale_overflow;

                        state <= SOFT_START;

                    end

                end

                // ------------------------------
                SOFT_START:
                begin

                    state <= SOFT_WAIT;

                end

                // ------------------------------
                SOFT_WAIT:
                begin

                    if (soft_done)
                    begin

                        if (row == 4'd15)
                            state <= VALUE_START;

                        else
                        begin

                            row <= row + 1'b1;

                            state <= SOFT_START;

                        end

                    end

                end

                // ------------------------------
                VALUE_START:
                begin

                    state <= VALUE_WAIT;

                end

                // ------------------------------
                VALUE_WAIT:
                begin

                    if (value_done)
                    begin

                        done <= 1;

                        state <= IDLE;

                    end

                end

                default:
                    state <= IDLE;

            endcase

        end

    end

endmodule