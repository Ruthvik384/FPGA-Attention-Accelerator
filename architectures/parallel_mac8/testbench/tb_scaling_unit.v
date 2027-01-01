
`timescale 1ns / 1ps

module tb_scaling_unit;

    reg clk;
    reg rst_n;
    reg valid_in;

    reg signed [31:0] score_in;

    wire signed [31:0] scaled_out;
    wire valid_out;

    integer errors;
    integer tests;

    scaling_unit dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(valid_in),
        .score_in(score_in),
        .scaled_out(scaled_out),
        .valid_out(valid_out)
    );

    // 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    task run_test;

        input signed [31:0] score;
        input signed [31:0] expected;

        integer cycles;

        begin

            // Apply input before rising edge
            @(negedge clk);

            score_in = score;
            valid_in = 1'b1;

            // Input captured at next rising edge
            @(negedge clk);

            valid_in = 1'b0;

            cycles = 0;

            // Wait for pipelined output
            while (valid_out !== 1'b1 &&
                   cycles < 20) begin

                @(negedge clk);
                cycles = cycles + 1;

            end

            tests = tests + 1;

            if (valid_out !== 1'b1) begin

                $display("ERROR: Output timeout");
                errors = errors + 1;

            end
            else begin

                $display(
                    "Input=%0d | Output=%0d | Expected=%0d",
                    score, scaled_out, expected
                );

                if (scaled_out !== expected) begin
                    $display("MISMATCH");
                    errors = errors + 1;
                end
                else begin
                    $display("PASS");
                end

            end

        end

    endtask

    initial begin

        rst_n = 0;
        valid_in = 0;
        score_in = 0;

        errors = 0;
        tests = 0;

        repeat (3) @(negedge clk);
        rst_n = 1;

        $display("================================");
        $display("PIPELINED SCALING UNIT TEST");
        $display("================================");

        run_test(32'sd100, 32'sd2317000);

        run_test(-32'sd100, -32'sd2317000);

        run_test(32'sd0, 32'sd0);

        run_test(32'sd1299, 32'sd30097830);

        // Positive saturation
        run_test(32'sd100000, 32'sh7FFFFFFF);

        // Negative saturation
        run_test(-32'sd100000, 32'sh80000000);

        // Additional tests
        run_test(32'sd1, 32'sd23170);

        run_test(-32'sd1, -32'sd23170);

        run_test(32'sd8, 32'sd185360);

        run_test(-32'sd8, -32'sd185360);

        $display("================================");
        $display("Total tests: %0d", tests);
        $display("Passed: %0d", tests - errors);
        $display("Failed: %0d", errors);

        if (errors == 0)
            $display("TEST PASSED: Pipelined Scaling Unit");
        else
            $display("TEST FAILED: %0d errors", errors);

        $display("================================");

        $finish;

    end

endmodule
