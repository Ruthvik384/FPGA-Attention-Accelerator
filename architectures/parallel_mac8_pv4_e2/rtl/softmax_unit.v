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

    // =====================================================
    // FSM STATES
    // =====================================================

    localparam IDLE      = 4'd0,
               MAX_PAIR  = 4'd1,
               MAX_FINAL = 4'd2,
               MAKE_IDX  = 4'd3,
               READ_LUT  = 4'd4,
               NORMALIZE = 4'd5,
               SEED      = 4'd6,
               NR_MUL    = 4'd7,
               NR_UPDATE = 4'd8,
               PROB_MUL  = 4'd9,
               FINISH    = 4'd10,
               NR_CORR   = 4'd11,
               NR_ACC    = 4'd12;

    reg [3:0] state;

    // =====================================================
    // INPUT AND MAXIMUM REGISTERS
    // =====================================================

    reg signed [31:0] a [0:3];

    reg signed [31:0] max01;
    reg signed [31:0] max23;
    reg signed [31:0] maximum;

    // =====================================================
    // EXPONENTIAL LUT SIGNALS
    // =====================================================

    reg [7:0] idx [0:3];

    wire [16:0] lut [0:3];

    reg [16:0] e [0:3];

    // =====================================================
    // DENOMINATOR CALCULATION
    // =====================================================

    wire [18:0] total;

    assign total = {2'b0, e[0]} +
                   {2'b0, e[1]} +
                   {2'b0, e[2]} +
                   {2'b0, e[3]};

    reg [18:0] denominator;

    // =====================================================
    // NEWTON-RAPHSON REGISTERS
    // =====================================================

    // Mantissa: 18 fractional bits
    // Reciprocal: 24 fractional bits

    reg [18:0] mantissa;
    reg [4:0] exponent;

    reg [24:0] reciprocal;

    reg iteration;

    reg [43:0] dr_product;

    reg [25:0] correction;

    // =====================================================
    // PIPELINED RECIPROCAL MULTIPLICATION
    // =====================================================

    wire [36:0] partial_low;
    wire [36:0] partial_high;

    assign partial_low =
        reciprocal[23:0] * correction[12:0];

    assign partial_high =
        reciprocal[23:0] * correction[25:13];

    reg [36:0] nr_low;
    reg [36:0] nr_high;

    wire [49:0] nr_product;

    assign nr_product =
        {13'b0, nr_low} +
        {nr_high, 13'b0};

    // =====================================================
    // PROBABILITY MULTIPLICATION
    // =====================================================

    reg [41:0] prob_product [0:3];

    wire [41:0] prob_mult [0:3];

    // =====================================================
    // OPTIMIZED LUT INDEX GENERATION
    //
    // distance = maximum - input
    //
    // Index = min(128, round(distance / 4096))
    //
    // Eliminates conditional negation and wide
    // rounding addition.
    // =====================================================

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

    // =====================================================
    // RECIPROCAL SEED LOOKUP TABLE
    // =====================================================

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

                default:
                    seed_lut = 25'd8521761;

            endcase

        end

    endfunction

    // =====================================================
    // FINAL PROBABILITY CALCULATION
    // =====================================================

    function [16:0] probability;

        input [41:0] prod;
        input [16:0] ev;
        input [18:0] den;
        input [4:0] k;

        reg [41:0] scaled;

        begin

            scaled = prod >> (k + 5'd8);

            if (den == 0)

                probability = 17'd0;

            else if (
                ({2'b0, ev} == den) ||
                (scaled > 65536)
            )

                probability = 17'd65536;

            else

                probability = scaled[16:0];

        end

    endfunction

    // =====================================================
    // FOUR PARALLEL EXPONENTIAL LUTS
    // =====================================================

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1)
        begin : LANE

            exp_lut rom (
                .index(idx[g]),
                .exp_value(lut[g])
            );

            assign prob_mult[g] =
                e[g] * reciprocal;

        end

    endgenerate

    // =====================================================
    // MAIN CONTROL FSM
    // =====================================================

    integer i;

    always @(posedge clk or negedge rst_n)
    begin

        if (!rst_n)
        begin

            state <= IDLE;

            valid_out <= 1'b0;

            p0 <= 17'd0;
            p1 <= 17'd0;
            p2 <= 17'd0;
            p3 <= 17'd0;

            max01 <= 32'd0;
            max23 <= 32'd0;
            maximum <= 32'd0;

            denominator <= 19'd0;
            mantissa <= 19'd0;
            exponent <= 5'd0;

            reciprocal <= 25'd0;
            dr_product <= 44'd0;
            correction <= 26'd0;

            nr_low <= 37'd0;
            nr_high <= 37'd0;

            iteration <= 1'b0;

            for (i = 0; i < 4; i = i + 1)
            begin

                a[i] <= 32'd0;

                idx[i] <= 8'd0;

                e[i] <= 17'd0;

                prob_product[i] <= 42'd0;

            end

        end

        else
        begin

            valid_out <= 1'b0;

            case (state)

                // =========================================
                // IDLE: CAPTURE INPUT SCORES
                // =========================================

                IDLE:
                begin

                    if (valid_in)
                    begin

                        a[0] <= x0;
                        a[1] <= x1;
                        a[2] <= x2;
                        a[3] <= x3;

                        state <= MAX_PAIR;

                    end

                end

                // =========================================
                // STAGE 1: PAIRWISE MAXIMUM
                // =========================================

                MAX_PAIR:
                begin

                    max01 <=
                        (a[0] > a[1]) ? a[0] : a[1];

                    max23 <=
                        (a[2] > a[3]) ? a[2] : a[3];

                    state <= MAX_FINAL;

                end

                // =========================================
                // STAGE 2: FINAL MAXIMUM
                // =========================================

                MAX_FINAL:
                begin

                    maximum <=
                        (max01 > max23) ? max01 : max23;

                    state <= MAKE_IDX;

                end

                // =========================================
                // STAGE 3: OPTIMIZED LUT INDEX
                // =========================================

                MAKE_IDX:
                begin

                    for (i = 0; i < 4; i = i + 1)
                    begin

                        idx[i] <= get_index(

                            $signed({
                                maximum[31],
                                maximum
                            })

                            -

                            $signed({
                                a[i][31],
                                a[i]
                            })

                        );

                    end

                    state <= READ_LUT;

                end

                // =========================================
                // STAGE 4: EXPONENTIAL LUT READ
                // =========================================

                READ_LUT:
                begin

                    for (i = 0; i < 4; i = i + 1)

                        e[i] <= lut[i];

                    state <= NORMALIZE;

                end

                // =========================================
                // STAGE 5: DENOMINATOR NORMALIZATION
                // =========================================

                NORMALIZE:
                begin

                    denominator <= total;

                    if (total[18])
                    begin

                        mantissa <= total;
                        exponent <= 5'd18;

                    end

                    else if (total[17])
                    begin

                        mantissa <= total << 1;
                        exponent <= 5'd17;

                    end

                    else
                    begin

                        mantissa <= total << 2;
                        exponent <= 5'd16;

                    end

                    state <= SEED;

                end

                // =========================================
                // STAGE 6: RECIPROCAL INITIAL ESTIMATE
                // =========================================

                SEED:
                begin

                    reciprocal <=
                        seed_lut(mantissa[17:14]);

                    iteration <= 1'b0;

                    state <= NR_MUL;

                end

                // =========================================
                // NR STAGE 1: D * R
                // =========================================

                NR_MUL:
                begin

                    dr_product <=
                        mantissa * reciprocal;

                    state <= NR_CORR;

                end

                // =========================================
                // NR STAGE 2: 2 - D * R
                // =========================================

                NR_CORR:
                begin

                    correction <=
                        26'd33554432 -
                        (dr_product >> 18);

                    state <= NR_UPDATE;

                end

                // =========================================
                // NR STAGE 3: PARTIAL MULTIPLICATION
                // =========================================

                NR_UPDATE:
                begin

                    nr_low <= partial_low;

                    nr_high <= partial_high;

                    state <= NR_ACC;

                end

                // =========================================
                // NR STAGE 4: RECIPROCAL UPDATE
                // =========================================

                NR_ACC:
                begin

                    reciprocal <= nr_product >> 24;

                    if (iteration)
                    begin

                        state <= PROB_MUL;

                    end

                    else
                    begin

                        iteration <= 1'b1;

                        state <= NR_MUL;

                    end

                end

                // =========================================
                // PARALLEL PROBABILITY MULTIPLICATION
                // =========================================

                PROB_MUL:
                begin

                    for (i = 0; i < 4; i = i + 1)

                        prob_product[i] <= prob_mult[i];

                    state <= FINISH;

                end

                // =========================================
                // FINAL OUTPUT
                // =========================================

                FINISH:
                begin

                    p0 <= probability(
                        prob_product[0],
                        e[0],
                        denominator,
                        exponent
                    );

                    p1 <= probability(
                        prob_product[1],
                        e[1],
                        denominator,
                        exponent
                    );

                    p2 <= probability(
                        prob_product[2],
                        e[2],
                        denominator,
                        exponent
                    );

                    p3 <= probability(
                        prob_product[3],
                        e[3],
                        denominator,
                        exponent
                    );

                    valid_out <= 1'b1;

                    state <= IDLE;

                end

                default:
                begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule