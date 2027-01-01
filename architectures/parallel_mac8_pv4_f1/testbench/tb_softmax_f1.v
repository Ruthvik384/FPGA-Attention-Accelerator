`timescale 1ns / 1ps

module tb_softmax_f1;

    reg clk = 0;

    always #5 clk = ~clk;

    reg rst_n = 0;
    reg valid_in = 0;

    reg [255:0] scores = 0;

    wire [135:0] probs;

    wire valid_out;
    wire busy;

    softmax_unit_f1 dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(valid_in),
        .scores(scores),
        .probs(probs),
        .valid_out(valid_out),
        .busy(busy)
    );

    reg [7:0] addr;

    wire [16:0] ev;

    exp_lut probe (
        .index(addr),
        .exp_value(ev)
    );

    reg [16:0] lut [0:128];

    integer x [0:7];

    integer n;
    integer j;
    integer c;
    integer seed;

    integer expected;
    integer got;
    integer error;

    integer max_error = 0;

    reg signed [63:0] maximum;
    reg signed [63:0] distance;
    reg signed [63:0] idx;
    reg signed [63:0] total;

    reg [63:0] e [0:7];

    initial
    begin

        $display("====================================");
        $display(" F1 EIGHT-TOKEN SOFTMAX VERIFICATION");
        $display("====================================");

        // Read the exact exponential LUT

        for (j = 0; j <= 128; j = j + 1)
        begin

            addr = j;

            #1;

            lut[j] = ev;

        end

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 7621;

        // Perform 1000 tests

        for (n = 0; n < 1000; n = n + 1)
        begin

            for (j = 0; j < 8; j = j + 1)

                x[j] = ($random(seed) % 1000000);

            case (n)

                // Equal scores

                0:
                begin

                    for (j = 0; j < 8; j = j + 1)

                        x[j] = 0;

                end

                // Signed extremes

                1:
                begin

                    for (j = 0; j < 8; j = j + 1)

                        x[j] = 32'h80000000;

                    x[7] = 32'h7fffffff;

                end

                // Rounding boundaries

                2:
                begin

                    x[0] = 0;
                    x[1] = -2047;
                    x[2] = -2048;
                    x[3] = -2049;

                    x[4] = -522239;
                    x[5] = -522240;
                    x[6] = -524288;
                    x[7] = -65536;

                end

                default: ;

            endcase

            // Reference maximum

            maximum = x[0];

            for (j = 1; j < 8; j = j + 1)

                if (x[j] > maximum)

                    maximum = x[j];

            total = 0;

            // Reference exponentials

            for (j = 0; j < 8; j = j + 1)
            begin

                scores[32*j +: 32] = x[j];

                distance = maximum - x[j];

                idx = (distance + 2048) >> 12;

                if (idx > 128)

                    idx = 128;

                e[j] = lut[idx];

                total = total + e[j];

            end

            if (busy)

                $fatal(1, "Unexpected busy");

            // Start hardware

            valid_in = 1;

            @(negedge clk);

            valid_in = 0;

            c = 0;

            while (
                valid_out !== 1'b1 &&
                c < 100
            )
            begin

                @(negedge clk);

                c = c + 1;

            end

            if (valid_out !== 1'b1 || c != 24)

                $fatal(1, "Unexpected latency: %0d", c);

            // Compare with exact integer division

            for (j = 0; j < 8; j = j + 1)
            begin

                expected = (e[j] * 65536) / total;

                if ((^probs[17*j +: 17]) === 1'bx)

                    $fatal(1, "Unknown probability output");

                got = probs[17*j +: 17];

                error = got - expected;

                if (error < 0)

                    error = -error;

                if (error > max_error)

                    max_error = error;

                if (error > 1)

                    $fatal(
                        1,
                        "Row %0d lane %0d: got %0d expected %0d",
                        n, j, got, expected
                    );

                if (n == 0)

                    $display(
                        "Uniform probability[%0d] = %0d",
                        j,
                        got
                    );

            end

            @(negedge clk);

            if (valid_out !== 0)

                $fatal(1, "Incorrect valid_out pulse");

        end

        $display("====================================");
        $display(" VERIFICATION PASSED");
        $display(" Total test rows       : 1000");
        $display(" Total probabilities   : 8000");
        $display(" Maximum error (LSB)   : %0d", max_error);
        $display(" Softmax latency       : %0d cycles", c);
        $display("====================================");

        $finish;

    end

endmodule


