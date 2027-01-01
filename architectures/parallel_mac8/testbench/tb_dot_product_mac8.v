
`timescale 1ns / 1ps

module tb_dot_product_mac8;

    parameter DATA_WIDTH = 8;
    parameter ACC_WIDTH  = 32;
    parameter VECTOR_LEN = 8;

    parameter NUM_TESTS = 108;

    reg clk;
    reg rst_n;
    reg start;

    reg signed [63:0] q_vector;
    reg signed [63:0] k_vector;

    wire signed [31:0] result;
    wire result_valid;
    wire busy;

    reg signed [31:0] expected [0:NUM_TESTS-1];

    integer sent;
    integer received;
    integer passed;
    integer failed;

    integer i;
    integer t;

    reg signed [7:0] q_element;
    reg signed [7:0] k_element;

    dot_product #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .VECTOR_LEN(VECTOR_LEN)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .q_vector(q_vector),
        .k_vector(k_vector),
        .result(result),
        .result_valid(result_valid),
        .busy(busy)
    );

    // 100 MHz clock
    initial clk = 0;

    always #5 clk = ~clk;

    // ==========================================
    // SEND ONE VECTOR PAIR
    // ==========================================

    task send_test;

        input [63:0] q_data;
        input [63:0] k_data;

        integer j;

        reg signed [7:0] a;
        reg signed [7:0] b;
        reg signed [31:0] sum;

        begin

            @(negedge clk);

            q_vector = q_data;
            k_vector = k_data;
            start = 1;

            sum = 0;

            for (j = 0; j < VECTOR_LEN;
                 j = j + 1) begin

                a = q_data[j*8 +: 8];
                b = k_data[j*8 +: 8];

                sum = sum + a*b;

            end

            expected[sent] = sum;

            sent = sent + 1;

        end

    endtask

    // ==========================================
    // PIPELINE OUTPUT SCOREBOARD
    // ==========================================

    always @(posedge clk) begin

        #1;

        if (rst_n && result_valid) begin

            if (received >= sent) begin

                $display("ERROR: Unexpected output");
                failed = failed + 1;

            end
            else if (result === expected[received]) begin

                $display(
                    "Test %0d PASS: Expected=%0d Actual=%0d",
                    received + 1,
                    expected[received],
                    result
                );

                passed = passed + 1;

            end
            else begin

                $display(
                    "Test %0d FAIL: Expected=%0d Actual=%0d",
                    received + 1,
                    expected[received],
                    result
                );

                failed = failed + 1;

            end

            received = received + 1;

        end

    end

    // ==========================================
    // MAIN TEST SEQUENCE
    // ==========================================

    initial begin

        rst_n = 0;
        start = 0;

        q_vector = 0;
        k_vector = 0;

        sent     = 0;
        received = 0;
        passed   = 0;
        failed   = 0;

        repeat (5) @(negedge clk);

        rst_n = 1;

        $display("==================================");
        $display("MAC8 PIPELINED DOT PRODUCT TEST");
        $display("==================================");

        // Test 1: All zeros
        send_test(
            64'h0000000000000000,
            64'h0000000000000000
        );

        // Test 2: All ones
        send_test(
            64'h0101010101010101,
            64'h0101010101010101
        );

        // Test 3: Maximum positive values
        send_test(
            64'h7F7F7F7F7F7F7F7F,
            64'h7F7F7F7F7F7F7F7F
        );

        // Test 4: Minimum negative values
        send_test(
            64'h8080808080808080,
            64'h8080808080808080
        );

        // Test 5: Opposite signs
        send_test(
            64'h7F7F7F7F7F7F7F7F,
            64'h8080808080808080
        );

        // Test 6: Mixed signed values
        send_test(
            64'h0807060504030201,
            64'hF8F9FAFBFCFDFEFF
        );

        // Test 7: Alternating extremes
        send_test(
            64'h7F807F807F807F80,
            64'h807F807F807F807F
        );

        // Test 8: One zero vector
        send_test(
            64'h0000000000000000,
            64'h123456789ABCDEF0
        );

        // 100 randomized tests
        // Inputs are sent on consecutive cycles.

        for (t = 0; t < 100; t = t + 1) begin

            begin : RANDOM_VECTOR

                reg [63:0] q_random;
                reg [63:0] k_random;

                for (i = 0; i < VECTOR_LEN;
                     i = i + 1) begin

                    q_element = $random;
                    k_element = $random;

                    q_random[i*8 +: 8] = q_element;
                    k_random[i*8 +: 8] = k_element;

                end

                send_test(q_random, k_random);

            end

        end

        // Stop sending new inputs
        @(negedge clk);
        start = 0;

        // Allow remaining pipeline data to finish
        repeat (8) @(negedge clk);

        $display("==================================");
        $display("FINAL TEST SUMMARY");
        $display("==================================");
        $display("Tests sent     : %0d", sent);
        $display("Tests received : %0d", received);
        $display("Tests passed   : %0d", passed);
        $display("Tests failed   : %0d", failed);

        if ((sent == NUM_TESTS) &&
            (received == NUM_TESTS) &&
            (passed == NUM_TESTS) &&
            (failed == 0)) begin

            $display("ALL MAC8 TESTS PASSED");

        end
        else begin

            $fatal(1, "MAC8 VERIFICATION FAILED");

        end

        $finish;

    end

    // Simulation timeout
    initial begin

        #100000;

        $fatal(1, "SIMULATION TIMEOUT");

    end

endmodule
