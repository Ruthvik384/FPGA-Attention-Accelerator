`timescale 1ns / 1ps

module tb_matrix_multiplier_f2;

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

    wire [8191:0] scores;

    wire done;
    wire busy;

    matrix_multiplier_f2 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),

        .scores(scores),

        .done(done),
        .busy(busy)

    );

    // =========================================
    // REFERENCE VARIABLES
    // =========================================

    integer n;
    integer r;
    integer c;
    integer d;
    integer i;

    integer seed;

    integer expected;
    integer actual;

    integer cycles;

    integer q [0:127];
    integer k [0:127];

    // =========================================
    // TEST PROCEDURE
    // =========================================

    initial begin

        $display(
            "=========================================="
        );

        $display(
            " F2 MAC8 MATRIX MULTIPLIER VERIFICATION"
        );

        $display(
            "=========================================="
        );

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 821;

        // =====================================
        // 100 MATRIX TEST CASES
        // =====================================

        for (n = 0; n < 100; n = n + 1) begin

            // =================================
            // GENERATE TEST MATRICES
            // =================================

            for (i = 0; i < 128; i = i + 1) begin

                q[i] = ($random(seed) & 255) - 128;

                k[i] = ($random(seed) & 255) - 128;

                case (n)

                    // Repeated one-hot rows.

                    0: begin

                        q[i] = ((i/8)%8 == i%8);

                        k[i] = q[i];

                    end

                    // Maximum positive dot product.

                    1: begin

                        q[i] = -128;
                        k[i] = -128;

                    end

                    // Negative dot product.

                    2: begin

                        q[i] = -128;
                        k[i] = 127;

                    end

                    // Positive signed extremes.

                    3: begin

                        q[i] = 127;
                        k[i] = 127;

                    end

                    default: begin
                    end

                endcase

                Q[8*i +: 8] = q[i];

                K[8*i +: 8] = k[i];

            end

            // =================================
            // START ACCELERATOR
            // =================================

            if (busy)

                $fatal(1, "Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // =================================
            // WAIT FOR COMPLETION
            // =================================

            while (
                done !== 1'b1 &&
                cycles < 300
            ) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            // =================================
            // VERIFY LATENCY
            // =================================

            if (
                done !== 1'b1 ||
                cycles != 261
            )

                $fatal(

                    1,

                    "Invalid latency: %0d",

                    cycles

                );

            // =================================
            // VERIFY ALL 256 SCORES
            // =================================

            for (r = 0; r < 16; r = r + 1) begin

                for (c = 0; c < 16; c = c + 1)
                begin

                    expected = 0;

                    // Software dot product.

                    for (d = 0; d < 8; d = d + 1)

                        expected = expected +

                            q[8*r+d] * k[8*c+d];

                    // Detect undefined values.

                    if (
                        (^scores[
                            32*(16*r+c) +: 32
                        ]) === 1'bx
                    )

                        $fatal(
                            1,
                            "Unknown score"
                        );

                    actual = $signed(

                        scores[32*(16*r+c) +: 32]

                    );

                    // Compare hardware and reference.

                    if (actual != expected)

                        $fatal(

                            1,

                            "Case %0d row %0d col %0d: actual %0d expected %0d",

                            n,
                            r,
                            c,
                            actual,
                            expected

                        );

                    // Print first score matrix.

                    if (n == 0)

                        $write("%5d ", actual);

                end

                if (n == 0)

                    $display("");

            end

            // =================================
            // VERIFY HANDSHAKE
            // =================================

            @(negedge clk);

            if (
                done !== 0 ||
                busy !== 0
            )

                $fatal(1, "Handshake error");

        end

        // =====================================
        // FINAL VERIFICATION REPORT
        // =====================================

        $display(
            "=========================================="
        );

        $display(" VERIFICATION PASSED");

        $display(
            "=========================================="
        );

        $display(
            "Matrix test cases : 100"
        );

        $display(
            "Scores verified   : 25600"
        );

        $display(
            "Maximum error     : 0"
        );

        $display(
            "Matrix latency    : %0d cycles",
            cycles
        );

        $display(
            "=========================================="
        );

        $finish;

    end

endmodule