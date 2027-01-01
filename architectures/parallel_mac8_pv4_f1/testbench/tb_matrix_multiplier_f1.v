`timescale 1ns / 1ps

module tb_matrix_multiplier_f1;

    reg clk = 0;

    always #5 clk = ~clk;

    reg rst_n = 0;
    reg start = 0;

    reg [511:0] Q = 0;
    reg [511:0] K = 0;

    wire [2047:0] scores;

    wire done;
    wire busy;

    matrix_multiplier_f1 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),

        .scores(scores),

        .done(done),
        .busy(busy)

    );

    integer n;
    integer r;
    integer c;
    integer d;
    integer i;

    integer seed;

    integer expected;
    integer actual;

    integer cycles;

    integer q [0:63];
    integer k [0:63];

    initial
    begin

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 821;

        $display("====================================");
        $display(" F1 MAC8 MATRIX VERIFICATION");
        $display("====================================");

        // Run 100 complete matrix multiplication tests

        for (n = 0; n < 100; n = n + 1)
        begin

            // Generate signed INT8 matrix elements

            for (i = 0; i < 64; i = i + 1)
            begin

                q[i] = ($random(seed) & 255) - 128;

                k[i] = ($random(seed) & 255) - 128;

                case (n)

                    // Identity matrices

                    0:
                    begin

                        q[i] = (i/8 == i%8);

                        k[i] = q[i];

                    end

                    // Maximum positive dot product

                    1:
                    begin

                        q[i] = -128;

                        k[i] = -128;

                    end

                    // Maximum negative dot product

                    2:
                    begin

                        q[i] = -128;

                        k[i] = 127;

                    end

                    // Positive extreme inputs

                    3:
                    begin

                        q[i] = 127;

                        k[i] = 127;

                    end

                    default: ;

                endcase

                Q[8*i +: 8] = q[i];

                K[8*i +: 8] = k[i];

            end

            if (busy)

                $fatal(1, "Unexpected busy");

            // Start matrix accelerator

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Wait for done

            while (
                done !== 1'b1 &&
                cycles < 100
            )
            begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (done !== 1'b1 || cycles != 69)

                $fatal(
                    1,
                    "Invalid latency: %0d",
                    cycles
                );

            // Compare every score with reference

            for (r = 0; r < 8; r = r + 1)
            begin

                for (c = 0; c < 8; c = c + 1)
                begin

                    expected = 0;

                    for (d = 0; d < 8; d = d + 1)
                    begin

                        expected = expected +

                            q[8*r+d] *

                            k[8*c+d];

                    end

                    if ((^scores[32*(8*r+c) +: 32])
                        === 1'bx)

                        $fatal(1, "Unknown score");

                    actual = $signed(

                        scores[32*(8*r+c) +: 32]

                    );

                    if (actual != expected)

                        $fatal(

                            1,

                            "Case %0d row %0d col %0d: actual %0d expected %0d",

                            n, r, c, actual, expected

                        );

                    if (n == 0)

                        $write("%5d ", actual);

                end

                if (n == 0)

                    $display("");

            end

            @(negedge clk);

            if (done !== 0 || busy !== 0)

                $fatal(1, "Handshake error");

        end

        $display("====================================");
        $display(" VERIFICATION PASSED");
        $display(" Matrix test cases : 100");
        $display(" Scores verified   : 6400");
        $display(" Maximum error     : 0");
        $display(" Matrix latency    : %0d cycles", cycles);
        $display("====================================");

        $finish;

    end

endmodule

