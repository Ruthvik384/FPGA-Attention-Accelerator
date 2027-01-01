`timescale 1ns / 1ps

module tb_f2_datapath;

    // =========================================
    // CLOCK AND RESET
    // =========================================

    reg clk = 0;
    reg rst_n = 0;

    reg start_s = 0;
    reg start_v = 0;

    always #5 clk = ~clk;

    // =========================================
    // SCALING DUT
    // =========================================

    reg [8191:0] scores = 0;

    wire [8191:0] scaled_scores;

    wire overflow;
    wire done_s;
    wire busy_s;

    scaling_unit_f2 sc (

        .clk(clk),
        .rst_n(rst_n),
        .start(start_s),

        .scores(scores),

        .scaled_scores(scaled_scores),

        .overflow(overflow),

        .done(done_s),
        .busy(busy_s)

    );

    // =========================================
    // VALUE MULTIPLIER DUT
    // =========================================

    reg [4351:0] P = 0;

    reg [1023:0] V = 0;

    wire [2047:0] O;

    wire done_v;
    wire busy_v;

    attention_value_multiplier_f2 pv (

        .clk(clk),
        .rst_n(rst_n),
        .start(start_v),

        .P(P),
        .V(V),
        .O(O),

        .done(done_v),
        .busy(busy_v)

    );

    // =========================================
    // REFERENCE VARIABLES
    // =========================================

    integer n;
    integer i;
    integer j;
    integer r;
    integer c;

    integer seed;

    integer s;

    integer expected;
    integer actual;

    integer cycles_s;
    integer cycles_v;

    integer p [0:255];

    integer v [0:127];

    integer expected_overflow;

    reg signed [63:0] raw;

    // =========================================
    // MAIN TEST PROCEDURE
    // =========================================

    initial begin

        $display(
            "=========================================="
        );

        $display(
            " F2 SCALING AND PV4 VERIFICATION"
        );

        $display(
            "=========================================="
        );

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 731;

        // =====================================
        // 100 TEST CASES
        // =====================================

        for (n = 0; n < 100; n = n + 1) begin

            expected_overflow = 0;

            // =================================
            // GENERATE TEST VECTORS
            // =================================

            for (i = 0; i < 256; i = i + 1)
            begin

                s = ($random(seed) % 131073);

                if (n == 0)

                    s = i - 32;

                if (n == 1)

                    s = 131072;

                if (n == 2)

                    s = -130048;

                scores[32*i +: 32] = s;

                // Generate probability codes.

                p[i] = $random(seed) & 65535;

                if (i < 128)

                    v[i] =
                        ($random(seed) & 255) - 128;

                // Uniform probability test.

                if (n == 0) begin

                    p[i] = 4096;

                    if (i < 128)

                        v[i] = i - 64;

                end

                // Negative extreme test.

                if (n == 1) begin

                    p[i] = 65536;

                    if (i < 128)

                        v[i] = -128;

                end

                // Positive extreme test.

                if (n == 2) begin

                    p[i] = 65536;

                    if (i < 128)

                        v[i] = 127;

                end

                // Pack input buses.

                P[17*i +: 17] = p[i];

                if (i < 128)

                    V[8*i +: 8] = v[i];

            end

            // =================================
            // RUN SCALING UNIT
            // =================================

            start_s = 1;

            @(negedge clk);

            start_s = 0;

            cycles_s = 0;

            while (
                done_s !== 1 &&
                cycles_s < 300
            ) begin

                @(negedge clk);

                cycles_s = cycles_s + 1;

            end

            if (
                done_s !== 1 ||
                cycles_s != 260
            )

                $fatal(
                    1,
                    "Scaling latency %0d",
                    cycles_s
                );

            // =================================
            // VERIFY ALL 256 SCALED SCORES
            // =================================

            for (i = 0; i < 256; i = i + 1)
            begin

                raw = $signed(scores[32*i +: 32]);

                raw = raw * 23170;

                // Reference saturation.

                if (raw > 64'sd2147483647)
                begin

                    expected = 32'h7fffffff;

                    expected_overflow = 1;

                end

                else if (raw < -64'sd2147483648)
                begin

                    expected = 32'h80000000;

                    expected_overflow = 1;

                end

                else

                    expected = raw;

                // Check undefined values.

                if (
                    (^scaled_scores[
                        32*i +: 32
                    ]) === 1'bx
                )

                    $fatal(
                        1,
                        "Unknown scaled score"
                    );

                actual = $signed(

                    scaled_scores[32*i +: 32]

                );

                if (actual != expected)

                    $fatal(

                        1,

                        "Scale mismatch case %0d index %0d",

                        n,
                        i

                    );

            end

            // Check overflow flag.

            if (overflow !== expected_overflow[0])

                $fatal(
                    1,
                    "Overflow flag mismatch"
                );

            // =================================
            // RUN PV4 VALUE MULTIPLIER
            // =================================

            start_v = 1;

            @(negedge clk);

            start_v = 0;

            cycles_v = 0;

            while (
                done_v !== 1 &&
                cycles_v < 600
            ) begin

                @(negedge clk);

                cycles_v = cycles_v + 1;

            end

            if (
                done_v !== 1 ||
                cycles_v != 516
            )

                $fatal(

                    1,

                    "PV latency %0d",

                    cycles_v

                );

            // =================================
            // VERIFY ALL 128 ATTENTION OUTPUTS
            // =================================

            for (r = 0; r < 16; r = r + 1)
            begin

                for (c = 0; c < 8; c = c + 1)
                begin

                    raw = 0;

                    // Exact reference accumulation.

                    for (j = 0; j < 16; j = j + 1)

                        raw = raw +

                            p[16*r+j] * v[8*j+c];

                    // Reference rounding.

                    expected =
                        (raw + 32768) >>> 16;

                    // Check undefined output.

                    if (
                        (^O[
                            16*(8*r+c) +: 16
                        ]) === 1'bx
                    )

                        $fatal(
                            1,
                            "Unknown output"
                        );

                    actual = $signed(

                        O[16*(8*r+c) +: 16]

                    );

                    if (actual != expected)

                        $fatal(

                            1,

                            "PV mismatch case %0d row %0d column %0d actual %0d expected %0d",

                            n,
                            r,
                            c,
                            actual,
                            expected

                        );

                end

            end

            @(negedge clk);

        end

        // =====================================
        // FINAL REPORT
        // =====================================

        $display(
            "=========================================="
        );

        $display(" VERIFICATION PASSED");

        $display(
            "=========================================="
        );

        $display(

            "Scaling: 25600 values, 0 mismatches, %0d cycles",

            cycles_s

        );

        $display(

            "PV4: 12800 values, 0 mismatches, %0d cycles",

            cycles_v

        );

        $display(
            "Overflow flags: 100/100 passed"
        );

        $display(
            "=========================================="
        );

        $finish;

    end

endmodule