
`timescale 1ns / 1ps

module tb_matrix_multiplier_mac8;

    parameter DATA_WIDTH = 8;
    parameter ACC_WIDTH  = 32;
    parameter N          = 4;
    parameter D          = 8;

    parameter NUM_TESTS = 105;

    reg clk;
    reg rst_n;
    reg start;

    reg [N*D*DATA_WIDTH-1:0] Q;
    reg [N*D*DATA_WIDTH-1:0] K;

    wire [N*N*ACC_WIDTH-1:0] S;

    wire done;
    wire busy;

    integer test_id;
    integer idx;

    integer passed;
    integer failed;

    integer cycles;
    integer total_cycles;
    integer min_cycles;
    integer max_cycles;

    integer latency_failed;

    // ==========================================
    // DUT INSTANTIATION
    // ==========================================

    matrix_multiplier #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .N(N),
        .D(D)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .Q(Q),
        .K(K),
        .S(S),
        .done(done),
        .busy(busy)
    );

    // ==========================================
    // 100 MHz CLOCK GENERATION
    // ==========================================

    initial clk = 0;

    always #5 clk = ~clk;

    // ==========================================
    // MATRIX MULTIPLICATION TEST TASK
    // ==========================================

    task run_test;

        input integer id;

        integer i;
        integer j;
        integer k;

        reg signed [DATA_WIDTH-1:0] q_val;
        reg signed [DATA_WIDTH-1:0] k_val;

        reg signed [ACC_WIDTH-1:0] expected;
        reg signed [ACC_WIDTH-1:0] actual;

        begin

            // Wait until DUT is available

            @(negedge clk);

            while (busy !== 1'b0)
                @(negedge clk);

            // Start matrix multiplication

            start = 1'b1;

            // Start accepted on this rising edge

            @(posedge clk);
            #1;

            @(negedge clk);
            start = 1'b0;

            cycles = 0;

            // Wait for completion

            while (done !== 1'b1) begin

                @(posedge clk);
                #1;

                cycles = cycles + 1;

                if (cycles > 1000) begin

                    $fatal(1,
                        "TIMEOUT: Matrix test %0d",
                        id);

                end

            end

            // ==================================
            // LATENCY STATISTICS
            // ==================================

            total_cycles = total_cycles + cycles;

            if (cycles < min_cycles)
                min_cycles = cycles;

            if (cycles > max_cycles)
                max_cycles = cycles;

            $display("");
            $display("==============================");
            $display("MATRIX TEST %0d", id);
            $display("Execution cycles: %0d", cycles);
            $display("==============================");

            // Expected latency for current N=4
            // controller: N*N + 5 cycles

            if (cycles != N*N + 5) begin

                latency_failed = latency_failed + 1;

                $display(
                    "LATENCY FAIL: Expected=%0d Actual=%0d",
                    N*N + 5, cycles
                );

            end

            // ==================================
            // REFERENCE MATRIX MULTIPLICATION
            // S = Q * transpose(K)
            // ==================================

            for (i = 0; i < N; i = i + 1) begin

                for (j = 0; j < N; j = j + 1) begin

                    expected = 0;

                    for (k = 0; k < D; k = k + 1) begin

                        q_val =
                            Q[(i*D+k)*DATA_WIDTH
                              +: DATA_WIDTH];

                        k_val =
                            K[(j*D+k)*DATA_WIDTH
                              +: DATA_WIDTH];

                        expected =
                            expected + q_val*k_val;

                    end

                    // Extract RTL result

                    actual =
                        S[(i*N+j)*ACC_WIDTH
                          +: ACC_WIDTH];

                    // Compare reference and RTL

                    if (actual === expected) begin

                        passed = passed + 1;

                        $display(
                            "S[%0d][%0d] PASS: Expected=%0d Actual=%0d",
                            i, j, expected, actual
                        );

                    end
                    else begin

                        failed = failed + 1;

                        $display(
                            "S[%0d][%0d] FAIL: Expected=%0d Actual=%0d",
                            i, j, expected, actual
                        );

                    end

                end

            end

        end

    endtask

    // ==========================================
    // MAIN TEST SEQUENCE
    // ==========================================

    initial begin

        rst_n = 0;
        start = 0;

        Q = 0;
        K = 0;

        passed = 0;
        failed = 0;

        total_cycles = 0;
        min_cycles = 32'h7FFFFFFF;
        max_cycles = 0;

        latency_failed = 0;

        // Apply reset

        repeat (5) @(negedge clk);

        rst_n = 1;

        $display("==================================");
        $display("MAC8 MATRIX MULTIPLIER TESTBENCH");
        $display("==================================");

        // ======================================
        // TEST 1: ALL ZEROS
        // Expected: Every S element = 0
        // ======================================

        Q = 0;
        K = 0;

        run_test(1);

        // ======================================
        // TEST 2: ALL ONES
        // Expected: Every S element = 8
        // ======================================

        Q = {N*D{8'h01}};
        K = {N*D{8'h01}};

        run_test(2);

        // ======================================
        // TEST 3: MAXIMUM POSITIVE VALUES
        // Expected: 8 * 127 * 127 = 129032
        // ======================================

        Q = {N*D{8'h7F}};
        K = {N*D{8'h7F}};

        run_test(3);

        // ======================================
        // TEST 4: MINIMUM NEGATIVE VALUES
        // Expected: 8 * -128 * -128 = 131072
        // ======================================

        Q = {N*D{8'h80}};
        K = {N*D{8'h80}};

        run_test(4);

        // ======================================
        // TEST 5: OPPOSITE SIGNS
        // Expected: 8 * 127 * -128 = -130048
        // ======================================

        Q = {N*D{8'h7F}};
        K = {N*D{8'h80}};

        run_test(5);

        // ======================================
        // TESTS 6-105: RANDOM MATRIX PAIRS
        // ======================================

        for (test_id = 6;
             test_id <= NUM_TESTS;
             test_id = test_id + 1) begin

            for (idx = 0;
                 idx < N*D;
                 idx = idx + 1) begin

                Q[idx*DATA_WIDTH +: DATA_WIDTH]
                    = $random;

                K[idx*DATA_WIDTH +: DATA_WIDTH]
                    = $random;

            end

            run_test(test_id);

        end

        // ======================================
        // FINAL TEST SUMMARY
        // ======================================

        $display("");
        $display("==================================");
        $display("MAC8 MATRIX MULTIPLIER SUMMARY");
        $display("==================================");

        $display("Matrix tests       : %0d",
                 NUM_TESTS);

        $display("Elements verified  : %0d",
                 passed + failed);

        $display("Elements passed    : %0d",
                 passed);

        $display("Elements failed    : %0d",
                 failed);

        $display("Minimum cycles     : %0d",
                 min_cycles);

        $display("Maximum cycles     : %0d",
                 max_cycles);

        $display("Average cycles     : %0.2f",
                 1.0*total_cycles/NUM_TESTS);

        $display("Average latency    : %0.2f ns",
                 10.0*total_cycles/NUM_TESTS);

        $display("Latency failures   : %0d",
                 latency_failed);

        $display("Pass percentage    : %0.2f%%",
                 100.0*passed/(passed+failed));

        $display("==================================");

        if ((failed == 0) &&
            (passed == NUM_TESTS*N*N) &&
            (latency_failed == 0)) begin

            $display("ALL MAC8 MATRIX TESTS PASSED");

        end
        else begin

            $fatal(1,
                "MAC8 MATRIX VERIFICATION FAILED");

        end

        $finish;

    end

    // ==========================================
    // SIMULATION WATCHDOG
    // ==========================================

    initial begin

        #1000000;

        $fatal(1, "SIMULATION TIMEOUT");

    end

endmodule
