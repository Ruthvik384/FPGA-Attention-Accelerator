`timescale 1ns / 1ps

module tb_value_multiplier_pv4;

    reg clk;
    reg rst_n;
    reg start;

    reg [271:0] P;
    reg [255:0] V;

    wire [511:0] O;
    wire done;
    wire busy;

    integer tests;
    integer passed;
    integer failed;
    integer latency_errors;

    integer i;
    integer t;

    integer min_cycles;
    integer max_cycles;
    integer total_cycles;

    // DUT instantiation

    attention_value_multiplier dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .P(P),
        .V(V),
        .O(O),
        .done(done),
        .busy(busy)
    );

    // 100 MHz clock

    initial clk = 0;
    always #5 clk = ~clk;

    // ==========================================
    // Reference model
    // ==========================================

    function signed [15:0] reference_value;

        input integer r;
        input integer c;

        integer k;
        integer signed p_int;
        integer signed v_int;
        integer signed acc;
        integer signed rounded;

        begin

            acc = 0;

            for (k = 0; k < 4; k = k + 1) begin

                p_int = P[(r*4+k)*17 +: 17];

                v_int = $signed(
                    V[(k*8+c)*8 +: 8]
                );

                acc = acc + p_int * v_int;

            end

            rounded = (acc + 32768) >>> 16;

            if (rounded > 32767)
                reference_value = 16'sh7FFF;

            else if (rounded < -32768)
                reference_value = 16'sh8000;

            else
                reference_value = rounded[15:0];

        end

    endfunction

    // ==========================================
    // Execute and verify one matrix test
    // ==========================================

    task run_test;

        integer r;
        integer c;
        integer cycles;

        reg signed [15:0] expected;
        reg signed [15:0] actual;

        begin

            @(negedge clk);
            start = 1;

            @(posedge clk);
            #1;

            @(negedge clk);
            start = 0;

            cycles = 0;

            while (done !== 1'b1) begin

                @(posedge clk);
                #1;

                cycles = cycles + 1;

                if (cycles > 500)
                    $fatal(1, "Timeout waiting for done");

            end

            tests = tests + 1;

            total_cycles = total_cycles + cycles;

            if (cycles < min_cycles)
                min_cycles = cycles;

            if (cycles > max_cycles)
                max_cycles = cycles;

            // Expected pipeline latency

            if (cycles != 37) begin

                latency_errors = latency_errors + 1;

                $display(
                    "LATENCY ERROR: Test=%0d cycles=%0d",
                    tests, cycles
                );

            end

            // Verify all 32 output elements

            for (r = 0; r < 4; r = r + 1) begin

                for (c = 0; c < 8; c = c + 1) begin

                    expected = reference_value(r, c);

                    actual = $signed(
                        O[(r*8+c)*16 +: 16]
                    );

                    if (actual === expected) begin

                        passed = passed + 1;

                    end
                    else begin

                        failed = failed + 1;

                        $display(
                            "FAIL: Test=%0d Row=%0d Col=%0d Expected=%0d Actual=%0d",
                            tests, r, c, expected, actual
                        );

                    end
                end
            end

            $display(
                "Test %0d completed: %0d cycles",
                tests, cycles
            );

        end

    endtask

    // ==========================================
    // Test sequence
    // ==========================================

    initial begin

        rst_n = 0;
        start = 0;

        P = 0;
        V = 0;

        tests = 0;
        passed = 0;
        failed = 0;
        latency_errors = 0;

        min_cycles = 100000;
        max_cycles = 0;
        total_cycles = 0;

        repeat (5) @(negedge clk);
        rst_n = 1;

        // ======================================
        // Test 1: All zeros
        // ======================================

        P = 0;
        V = 0;

        run_test;

        // ======================================
        // Test 2: Uniform attention, V = 127
        // ======================================

        for (i = 0; i < 16; i = i + 1)
            P[i*17 +: 17] = 17'd16384;

        for (i = 0; i < 32; i = i + 1)
            V[i*8 +: 8] = 8'd127;

        run_test;

        // ======================================
        // Test 3: Uniform attention, V = -128
        // ======================================

        for (i = 0; i < 32; i = i + 1)
            V[i*8 +: 8] = 8'h80;

        run_test;

        // ======================================
        // Test 4: Mixed positive and negative V
        // ======================================

        for (i = 0; i < 32; i = i + 1)
            V[i*8 +: 8] =
                (i % 2 == 0) ? 8'd127 : 8'h80;

        run_test;

        // ======================================
        // Test 5: Identity attention matrix
        // ======================================

        P = 0;

        for (i = 0; i < 4; i = i + 1)
            P[(i*4+i)*17 +: 17] = 17'd65536;

        for (i = 0; i < 32; i = i + 1)
            V[i*8 +: 8] = $urandom_range(255, 0);

        run_test;

        // ======================================
        // Test 6: Positive half-way rounding
        // ======================================

        P = 0;
        V = 0;

        for (i = 0; i < 4; i = i + 1)
            P[(i*4)*17 +: 17] = 17'd32768;

        for (i = 0; i < 8; i = i + 1)
            V[i*8 +: 8] = 8'd1;

        run_test;

        // ======================================
        // Test 7: Negative half-way rounding
        // ======================================

        for (i = 0; i < 8; i = i + 1)
            V[i*8 +: 8] = 8'hFF;

        run_test;

        // ======================================
        // Tests 8-107: Randomized matrices
        // ======================================

        for (t = 0; t < 100; t = t + 1) begin

            for (i = 0; i < 16; i = i + 1)
                P[i*17 +: 17] =
                    $urandom_range(65536, 0);

            for (i = 0; i < 32; i = i + 1)
                V[i*8 +: 8] =
                    $urandom_range(255, 0);

            run_test;

        end

        // ======================================
        // Final verification summary
        // ======================================

        $display("");
        $display("==================================");
        $display(" PARALLEL PV VERIFICATION SUMMARY");
        $display("==================================");

        $display("Matrix tests      : %0d", tests);
        $display("Total elements    : %0d", tests*32);
        $display("Passed elements   : %0d", passed);
        $display("Failed elements   : %0d", failed);

        $display("Minimum cycles    : %0d", min_cycles);
        $display("Maximum cycles    : %0d", max_cycles);

        $display(
            "Average cycles    : %0.2f",
            $itor(total_cycles)/tests
        );

        $display("Latency errors    : %0d", latency_errors);

        $display(
            "Latency at 100MHz : %0.2f ns",
            ($itor(total_cycles)/tests)*10.0
        );

        if (failed == 0 && latency_errors == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $fatal(1, "RESULT: VERIFICATION FAILED");

        $display("==================================");

        $finish;

    end

    // ==========================================
    // Global watchdog
    // ==========================================

    initial begin
        #1000000;
        $fatal(1, "Global simulation timeout");
    end

endmodule