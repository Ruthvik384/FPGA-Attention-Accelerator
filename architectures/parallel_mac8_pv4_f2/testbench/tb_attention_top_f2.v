`timescale 1ns / 1ps

module tb_attention_top_f2;

    // =========================================
    // CLOCK AND RESET
    // =========================================

    reg clk = 0;

    reg rst_n = 0;

    reg start = 0;

    always #5 clk = ~clk;

    // =========================================
    // DUT INTERFACE
    // =========================================

    reg [1023:0] Q = 0;
    reg [1023:0] K = 0;
    reg [1023:0] V = 0;

    wire [2047:0] O;

    wire [8191:0] scores;
    wire [8191:0] scaled_scores;

    wire [4351:0] P;

    wire done;
    wire busy;
    wire overflow;

    attention_top_f2 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O),

        .done(done),
        .busy(busy),
        .overflow(overflow),

        .scores(scores),
        .scaled_scores(scaled_scores),
        .P(P)

    );

    // =========================================
    // REFERENCE EXPONENTIAL LUT
    // =========================================

    reg [7:0] addr;

    wire [16:0] ev;

    exp_lut probe (

        .index(addr),

        .exp_value(ev)

    );

    reg [16:0] lut [0:128];

    // =========================================
    // REFERENCE ARRAYS
    // =========================================

    integer q [0:127];
    integer k [0:127];
    integer v [0:127];

    integer x [0:255];

    integer p_ref [0:255];
    integer p_hw [0:255];

    reg [63:0] e [0:15];

    reg [63:0] den;

    reg signed [63:0] raw;
    reg signed [63:0] acc_ref;
    reg signed [63:0] max_score;
    reg signed [63:0] distance;
    reg signed [63:0] idx;

    // =========================================
    // TEST VARIABLES
    // =========================================

    integer n;
    integer i;
    integer r;
    integer c;
    integer j;

    integer seed;

    integer score;
    integer expected;
    integer actual;
    integer err;

    integer cycles;
    integer latency;

    integer max_p_error = 0;
    integer max_o_error = 0;

    integer norm_error;
    integer max_norm_error = 0;

    integer sum_p;

    reg expected_overflow;

    // =========================================
    // MAIN TEST PROCEDURE
    // =========================================

    initial begin

        $display(
            "=========================================="
        );

        $display(
            " F2 FULL ATTENTION ACCELERATOR TEST"
        );

        $display(
            "=========================================="
        );

        // Capture exponential LUT values.

        for (i = 0; i <= 128; i = i + 1)
        begin

            addr = i;

            #1;

            lut[i] = ev;

        end

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 8471;

        // =====================================
        // RUN 100 TEST CASES
        // =====================================

        for (n = 0; n < 100; n = n + 1)
        begin

            // =================================
            // GENERATE Q, K AND V MATRICES
            // =================================

            for (i = 0; i < 128; i = i + 1)
            begin

                q[i] = ($random(seed) & 31) - 16;

                k[i] = ($random(seed) & 31) - 16;

                v[i] = ($random(seed) & 255) - 128;

                // Repeated one-hot vectors.

                if (n == 0) begin

                    q[i] = ((i/8)%8 == i%8);

                    k[i] = q[i];

                    v[i] = i - 64;

                end

                // Equal attention scores.

                if (n == 1) begin

                    q[i] = 0;

                    k[i] = 0;

                    v[i] = -8;

                end

                // Extreme values and overflow.

                if (n == 2) begin

                    q[i] = -128;

                    k[i] =
                        (i/8 < 8) ? -128 : 127;

                end

                Q[8*i +: 8] = q[i];

                K[8*i +: 8] = k[i];

                V[8*i +: 8] = v[i];

            end

            // =================================
            // START ATTENTION ACCELERATOR
            // =================================

            expected_overflow = 0;

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Verify that internal input buffers
            // preserve the active transaction.

            Q = 0;

            K = 0;

            V = 0;

            // =================================
            // WAIT FOR COMPLETION
            // =================================

            while (
                done !== 1 &&
                cycles < 2000
            )
            begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (
                done !== 1 ||
                busy !== 0
            )

                $fatal(

                    1,

                    "Timeout or busy stuck, case %0d",

                    n

                );

            // =================================
            // LATENCY VERIFICATION
            // =================================

            if (n == 0) begin

                latency = cycles;

                $display(

                    "First case latency: %0d",

                    cycles

                );

            end

            if (cycles != latency)

                $fatal(
                    1,
                    "Latency changed"
                );

            // =================================
            // VERIFY MATRIX AND SCALING
            // =================================

            for (r = 0; r < 16; r = r + 1)

                for (c = 0; c < 16; c = c + 1)
                begin

                    score = 0;

                    // Reference dot product.

                    for (j = 0; j < 8; j = j + 1)

                        score = score +

                            q[8*r+j] * k[8*c+j];

                    actual = $signed(

                        scores[32*(16*r+c) +: 32]

                    );

                    if (actual !== score)

                        $fatal(

                            1,

                            "Score mismatch case %0d",

                            n

                        );

                    // Reference scaling.

                    raw = score;

                    raw = raw * 23170;

                    if (raw > 64'sd2147483647)
                    begin

                        expected = 32'h7fffffff;

                        expected_overflow = 1;

                    end

                    else if (
                        raw < -64'sd2147483648
                    )
                    begin

                        expected = 32'h80000000;

                        expected_overflow = 1;

                    end

                    else

                        expected = raw;

                    x[16*r+c] = expected;

                    actual = $signed(

                        scaled_scores[
                            32*(16*r+c) +: 32
                        ]

                    );

                    if (actual !== expected)

                        $fatal(

                            1,

                            "Scale mismatch case %0d",

                            n

                        );

                end

            // Verify overflow.

            if (overflow !== expected_overflow)

                $fatal(
                    1,
                    "Overflow mismatch"
                );

            // =================================
            // VERIFY SOFTMAX ROW BY ROW
            // =================================

            for (r = 0; r < 16; r = r + 1)
            begin

                max_score = x[16*r];

                // Find reference maximum.

                for (j = 1; j < 16; j = j + 1)

                    if (x[16*r+j] > max_score)

                        max_score = x[16*r+j];

                den = 0;

                // Reference exponential sum.

                for (j = 0; j < 16; j = j + 1)
                begin

                    distance =
                        max_score - x[16*r+j];

                    idx =
                        (distance + 2048) >>> 12;

                    if (idx > 128)

                        idx = 128;

                    e[j] = lut[idx];

                    den = den + e[j];

                end

                sum_p = 0;

                // Exact division reference.

                for (j = 0; j < 16; j = j + 1)
                begin

                    i = 16*r+j;

                    expected =

                        (e[j] * 65536) / den;

                    if (
                        (^P[17*i +: 17]) === 1'bx
                    )

                        $fatal(
                            1,
                            "Unknown probability"
                        );

                    actual = P[17*i +: 17];

                    p_ref[i] = expected;

                    p_hw[i] = actual;

                    sum_p = sum_p + actual;

                    err = actual - expected;

                    if (err < 0)

                        err = -err;

                    if (err > max_p_error)

                        max_p_error = err;

                    if (
                        err > 1 ||
                        actual > 65536
                    )

                        $fatal(

                            1,

                            "Probability mismatch case %0d row %0d lane %0d",

                            n,
                            r,
                            j

                        );

                end

                // Probability normalization.

                norm_error = sum_p - 65536;

                if (norm_error < 0)

                    norm_error = -norm_error;

                if (norm_error > max_norm_error)

                    max_norm_error = norm_error;

                if (norm_error > 32)

                    $fatal(
                        1,
                        "Normalization error"
                    );

                // =============================
                // VERIFY FINAL OUTPUT
                // =============================

                for (c = 0; c < 8; c = c + 1)
                begin

                    raw = 0;

                    acc_ref = 0;

                    for (j = 0; j < 16; j = j + 1)
                    begin

                        raw = raw +

                            p_hw[16*r+j] * v[8*j+c];

                        acc_ref = acc_ref +

                            p_ref[16*r+j] * v[8*j+c];

                    end

                    // Verify PV4 rounding.

                    expected =
                        (raw + 32768) >>> 16;

                    actual = $signed(

                        O[16*(8*r+c) +: 16]

                    );

                    if (actual !== expected)

                        $fatal(

                            1,

                            "Output mismatch case %0d",

                            n

                        );

                    // Compare against exact division.

                    expected =

                        (acc_ref + 32768) >>> 16;

                    err = actual - expected;

                    if (err < 0)

                        err = -err;

                    if (err > max_o_error)

                        max_o_error = err;

                    if (err > 1)

                        $fatal(

                            1,

                            "Fixed reference output mismatch"

                        );

                end

            end

            // Verify single-cycle done.

            @(negedge clk);

            if (done !== 0)

                $fatal(
                    1,
                    "Done not single cycle"
                );

        end

        // =====================================
        // FINAL REPORT
        // =====================================

        $display(
            "=========================================="
        );

        $display(
            " F2 FULL ATTENTION VERIFICATION PASSED"
        );

        $display(
            "=========================================="
        );

        $display("Test cases: 100");

        $display(
            "Scores: 25600, mismatches: 0"
        );

        $display(
            "Scaled scores: 25600, mismatches: 0"
        );

        $display(

            "Probabilities: 25600, max error: %0d LSB",

            max_p_error

        );

        $display(

            "Maximum row normalization error: %0d LSB",

            max_norm_error

        );

        $display(
            "Outputs: 12800, rounding mismatches: 0"
        );

        $display(

            "Output max error vs LUT/exact division reference: %0d LSB",

            max_o_error

        );

        $display(
            "Overflow flags: 100/100 passed"
        );

        $display(

            "Full attention latency: %0d cycles",

            latency

        );

        $display(
            "=========================================="
        );

        $finish;

    end

endmodule