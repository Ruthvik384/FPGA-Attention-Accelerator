`timescale 1ns / 1ps

module softmax_unit_f2 (
    input wire clk,
    input wire rst_n,
    input wire valid_in,
    input wire [511:0] scores,

    output reg [271:0] probs,
    output reg valid_out,
    output wire busy
);

    localparam IDLE       = 0,
               MAX_PAIR   = 1,
               MAX_QUAD   = 2,
               MAX_FINAL  = 3,
               MAKE_IDX   = 4,
               READ_LUT   = 5,
               NORMALIZE  = 6,
               SEED       = 7,
               NR_MUL     = 8,
               NR_CORR    = 9,
               NR_UPDATE  = 10,
               NR_ACC     = 11,
               PROB_MUL   = 12,
               STORE      = 13,
               SUM_PAIR   = 14,
               SUM_QUAD   = 15,
               SUM_TOTAL  = 16,
               MAX_OCT    = 17,
               SUM_OCT    = 18;

    reg [4:0] state;

    assign busy = (state != IDLE);

    reg [1:0] group_sel;

    reg signed [31:0] a [0:15];

    reg signed [31:0] pair_max [0:7];
    reg signed [31:0] quad [0:3];
    reg signed [31:0] oct [0:1];

    reg signed [31:0] maximum;

    reg [7:0] idx [0:3];
    wire [16:0] lut [0:3];

    reg [16:0] e [0:15];

    reg [17:0] exp_pair [0:7];
    reg [18:0] exp_quad [0:3];
    reg [19:0] exp_oct [0:1];

    reg [20:0] denominator;
    reg [20:0] mantissa;

    reg [4:0] exponent;
    reg [24:0] reciprocal;

    reg iteration;

    reg [45:0] dr_product;
    reg [25:0] correction;

    wire [37:0] partial_low =
        reciprocal * correction[12:0];

    wire [37:0] partial_high =
        reciprocal * correction[25:13];

    reg [37:0] nr_low;
    reg [37:0] nr_high;

    wire [50:0] nr_product =
        {13'b0, nr_low} +
        {nr_high, 13'b0};

    reg [41:0] prob_product [0:3];
    reg prob_is_one [0:3];
    wire [41:0] prob_mult [0:3];

    wire signed [31:0] lane_a [0:3];
    wire [16:0] lane_e [0:3];

    // ==========================================
    // EXPONENTIAL LUT INDEX
    // ==========================================

    function [7:0] get_index;

        input [32:0] distance;

        begin

            if (|distance[32:19])
                get_index = 8'd128;

            else
                get_index =
                    {1'b0, distance[18:12]} +
                    {7'b0, distance[11]};

        end

    endfunction

    // ==========================================
    // RECIPROCAL SEED LUT
    // ==========================================

    function [24:0] seed_lut;

        input [3:0] addr;

        begin

            case (addr)

                4'd0:  seed_lut = 25'd16268816;
                4'd1:  seed_lut = 25'd15339169;
                4'd2:  seed_lut = 25'd14510025;
                4'd3:  seed_lut = 25'd13765921;

                4'd4:  seed_lut = 25'd13094412;
                4'd5:  seed_lut = 25'd12485370;
                4'd6:  seed_lut = 25'd11930465;
                4'd7:  seed_lut = 25'd11422785;

                4'd8:  seed_lut = 25'd10956549;
                4'd9:  seed_lut = 25'd10526881;
                4'd10: seed_lut = 25'd10129640;
                4'd11: seed_lut = 25'd9761289;

                4'd12: seed_lut = 25'd9418788;
                4'd13: seed_lut = 25'd9099507;
                4'd14: seed_lut = 25'd8801162;
                4'd15: seed_lut = 25'd8521761;

            endcase

        end

    endfunction

    // ==========================================
    // PROBABILITY CONVERSION
    // ==========================================

    function [16:0] probability;

        input [41:0] prod;
        input is_one;
        input [20:0] den;
        input [4:0] k;

        reg [17:0] scaled;

        begin

            case (k)

                5'd16: scaled = prod[41:24];

                5'd17: scaled =
                    {1'b0,prod[41:25]};

                5'd18: scaled =
                    {2'b0,prod[41:26]};

                5'd19: scaled =
                    {3'b0,prod[41:27]};

                5'd20: scaled =
                    {4'b0,prod[41:28]};

                default: scaled = 0;

            endcase

            if (den == 0)
                probability = 0;

            else if (
                is_one ||
                scaled > 18'd65536
            )
                probability = 17'd65536;

            else
                probability = scaled[16:0];

        end

    endfunction

    // ==========================================
    // OPTIMIZED FOUR-LANE DATAPATH
    // ==========================================

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1)
        begin: LANE

            assign lane_a[g] =
                (group_sel == 2'd0) ? a[g] :
                (group_sel == 2'd1) ? a[4+g] :
                (group_sel == 2'd2) ? a[8+g] :
                                      a[12+g];

            assign lane_e[g] =
                (group_sel == 2'd0) ? e[g] :
                (group_sel == 2'd1) ? e[4+g] :
                (group_sel == 2'd2) ? e[8+g] :
                                      e[12+g];

            exp_lut rom (
                .index(idx[g]),
                .exp_value(lut[g])
            );

            assign prob_mult[g] =
                lane_e[g] * reciprocal;

        end

    endgenerate

    // ==========================================
    // SOFTMAX CONTROL FSM
    // ==========================================

    integer i;

    always @(posedge clk or negedge rst_n)
    begin

        if (!rst_n)
        begin

            state <= IDLE;

            group_sel <= 0;
            valid_out <= 0;
            probs <= 0;

            maximum <= 0;
            denominator <= 0;
            mantissa <= 0;

            exponent <= 0;
            reciprocal <= 0;
            iteration <= 0;

            dr_product <= 0;
            correction <= 0;

            nr_low <= 0;
            nr_high <= 0;

            for (i=0; i<16; i=i+1)
            begin
                a[i] <= 0;
                e[i] <= 0;
            end

            for (i=0; i<8; i=i+1)
            begin
                pair_max[i] <= 0;
                exp_pair[i] <= 0;
            end

            for (i=0; i<4; i=i+1)
            begin
                quad[i] <= 0;
                exp_quad[i] <= 0;
                idx[i] <= 0;
                prob_product[i] <= 0;
                prob_is_one[i] <= 0;
            end

            for (i=0; i<2; i=i+1)
            begin
                oct[i] <= 0;
                exp_oct[i] <= 0;
            end

        end

        else
        begin

            valid_out <= 0;

            case (state)

                // ------------------------------
                IDLE:
                begin

                    if (valid_in)
                    begin

                        for (i=0; i<16; i=i+1)
                            a[i] <= scores[32*i+:32];

                        denominator <= 0;
                        group_sel <= 0;

                        state <= MAX_PAIR;

                    end

                end

                // ------------------------------
                MAX_PAIR:
                begin

                    for (i=0; i<8; i=i+1)
                        pair_max[i] <=
                            (a[2*i] > a[2*i+1]) ?
                            a[2*i] : a[2*i+1];

                    state <= MAX_QUAD;

                end

                // ------------------------------
                MAX_QUAD:
                begin

                    for (i=0; i<4; i=i+1)
                        quad[i] <=
                            (pair_max[2*i] >
                             pair_max[2*i+1]) ?
                             pair_max[2*i] :
                             pair_max[2*i+1];

                    state <= MAX_OCT;

                end

                // ------------------------------
                MAX_OCT:
                begin

                    for (i=0; i<2; i=i+1)
                        oct[i] <=
                            (quad[2*i] > quad[2*i+1]) ?
                             quad[2*i] :
                             quad[2*i+1];

                    state <= MAX_FINAL;

                end

                // ------------------------------
                MAX_FINAL:
                begin

                    maximum <=
                        (oct[0] > oct[1]) ?
                         oct[0] : oct[1];

                    state <= MAKE_IDX;

                end

                // ------------------------------
                MAKE_IDX:
                begin

                    for (i=0; i<4; i=i+1)

                        idx[i] <= get_index(
                            $signed({
                                maximum[31],
                                maximum
                            }) -
                            $signed({
                                lane_a[i][31],
                                lane_a[i]
                            })
                        );

                    state <= READ_LUT;

                end

                // ------------------------------
                // OPTIMIZED FIXED BANK WRITES
                // ------------------------------

                READ_LUT:
                begin

                    case (group_sel)

                        2'd0:
                            for (i=0; i<4; i=i+1)
                                e[i] <= lut[i];

                        2'd1:
                            for (i=0; i<4; i=i+1)
                                e[4+i] <= lut[i];

                        2'd2:
                            for (i=0; i<4; i=i+1)
                                e[8+i] <= lut[i];

                        2'd3:
                            for (i=0; i<4; i=i+1)
                                e[12+i] <= lut[i];

                    endcase

                    if (group_sel == 3)
                    begin
                        group_sel <= 0;
                        state <= SUM_PAIR;
                    end

                    else
                    begin
                        group_sel <= group_sel + 1'b1;
                        state <= MAKE_IDX;
                    end

                end

                // ------------------------------
                SUM_PAIR:
                begin

                    for (i=0; i<8; i=i+1)

                        exp_pair[i] <=
                            {1'b0, e[2*i]} +
                            {1'b0, e[2*i+1]};

                    state <= SUM_QUAD;

                end

                // ------------------------------
                SUM_QUAD:
                begin

                    for (i=0; i<4; i=i+1)

                        exp_quad[i] <=
                            {1'b0, exp_pair[2*i]} +
                            {1'b0, exp_pair[2*i+1]};

                    state <= SUM_OCT;

                end

                // ------------------------------
                SUM_OCT:
                begin

                    for (i=0; i<2; i=i+1)

                        exp_oct[i] <=
                            {1'b0, exp_quad[2*i]} +
                            {1'b0, exp_quad[2*i+1]};

                    state <= SUM_TOTAL;

                end

                // ------------------------------
                SUM_TOTAL:
                begin

                    denominator <=
                        {1'b0, exp_oct[0]} +
                        {1'b0, exp_oct[1]};

                    state <= NORMALIZE;

                end

                // ------------------------------
                NORMALIZE:
                begin

                    if (denominator[20])
                    begin
                        mantissa <= denominator;
                        exponent <= 20;
                    end

                    else if (denominator[19])
                    begin
                        mantissa <= denominator << 1;
                        exponent <= 19;
                    end

                    else if (denominator[18])
                    begin
                        mantissa <= denominator << 2;
                        exponent <= 18;
                    end

                    else if (denominator[17])
                    begin
                        mantissa <= denominator << 3;
                        exponent <= 17;
                    end

                    else
                    begin
                        mantissa <= denominator << 4;
                        exponent <= 16;
                    end

                    state <= SEED;

                end

                // ------------------------------
                SEED:
                begin

                    reciprocal <=
                        seed_lut(mantissa[19:16]);

                    iteration <= 0;

                    state <= NR_MUL;

                end

                // ------------------------------
                NR_MUL:
                begin

                    dr_product <= mantissa * reciprocal;

                    state <= NR_CORR;

                end

                // ------------------------------
                NR_CORR:
                begin

                    correction <=
                        26'd33554432 -
                        (dr_product >> 20);

                    state <= NR_UPDATE;

                end

                // ------------------------------
                NR_UPDATE:
                begin

                    nr_low <= partial_low;
                    nr_high <= partial_high;

                    state <= NR_ACC;

                end

                // ------------------------------
                NR_ACC:
                begin

                    reciprocal <= nr_product >> 24;

                    if (iteration)
                        state <= PROB_MUL;

                    else
                    begin
                        iteration <= 1;
                        state <= NR_MUL;
                    end

                end

                // ------------------------------
                PROB_MUL:
                begin

                    for (i=0; i<4; i=i+1) begin

                        prob_product[i] <= prob_mult[i];

                        prob_is_one[i] <=
                            ({4'b0,lane_e[i]} == denominator);

                    end

                    state <= STORE;

                end

                // ------------------------------
                // OPTIMIZED PROBABILITY WRITES
                // ------------------------------

                STORE:
                begin

                    case (group_sel)

                        2'd0:
                            for (i=0; i<4; i=i+1)

                                probs[17*i+:17] <=
                                    probability(
                                        prob_product[i], prob_is_one[i],
                                        denominator,
                                        exponent
                                    );

                        2'd1:
                            for (i=0; i<4; i=i+1)

                                probs[68+17*i+:17] <=
                                    probability(
                                        prob_product[i], prob_is_one[i],
                                        denominator,
                                        exponent
                                    );

                        2'd2:
                            for (i=0; i<4; i=i+1)

                                probs[136+17*i+:17] <=
                                    probability(
                                        prob_product[i], prob_is_one[i],
                                        denominator,
                                        exponent
                                    );

                        2'd3:
                            for (i=0; i<4; i=i+1)

                                probs[204+17*i+:17] <=
                                    probability(
                                        prob_product[i], prob_is_one[i],
                                        denominator,
                                        exponent
                                    );

                    endcase

                    if (group_sel == 3)
                    begin

                        valid_out <= 1;
                        group_sel <= 0;
                        state <= IDLE;

                    end

                    else
                    begin

                        group_sel <= group_sel + 1'b1;
                        state <= PROB_MUL;

                    end

                end

                default:
                    state <= IDLE;

            endcase

        end

    end

endmodule