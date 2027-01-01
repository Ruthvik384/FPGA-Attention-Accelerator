`timescale 1ns / 1ps

module tb_attention_extended;

    parameter NUM_TESTS = 100;
    parameter MAX_CYCLES = 10000;

    reg clk;
    reg rst_n;
    reg start;

    reg [255:0] Q;
    reg [255:0] K;
    reg [255:0] V;

    wire [511:0] O;

    wire done;
    wire busy;

    reg [255:0] Q_mem [0:NUM_TESTS-1];
    reg [255:0] K_mem [0:NUM_TESTS-1];
    reg [255:0] V_mem [0:NUM_TESTS-1];

    integer test_id;
    integer cycles;
    integer output_file;
    integer cycle_file;

    integer min_cycles;
    integer max_cycles;
    integer total_cycles;

    attention_top dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O),

        .done(done),
        .busy(busy)

    );

    // 100 MHz clock

    initial clk = 0;

    always #5 clk = ~clk;


    initial begin

        rst_n = 0;
        start = 0;

        Q = 0;
        K = 0;
        V = 0;

        cycles = 0;

        min_cycles = MAX_CYCLES;
        max_cycles = 0;
        total_cycles = 0;

        $readmemh(
            "sim_output/extended/Q_tests.hex",
            Q_mem
        );

        $readmemh(
            "sim_output/extended/K_tests.hex",
            K_mem
        );

        $readmemh(
            "sim_output/extended/V_tests.hex",
            V_mem
        );

        output_file = $fopen(
            "sim_output/extended/rtl_outputs.hex",
            "w"
        );

        cycle_file = $fopen(
            "sim_output/extended/cycles.csv",
            "w"
        );

        if (output_file == 0 || cycle_file == 0)
            $fatal(1, "Cannot open output files");

        $fdisplay(cycle_file, "test_id,cycles");

        repeat (5) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        $display(
            "========================================"
        );

        $display(
            "EXTENDED ATTENTION VERIFICATION"
        );

        $display(
            "========================================"
        );


        for (
            test_id = 0;
            test_id < NUM_TESTS;
            test_id = test_id + 1
        ) begin

            @(negedge clk);

            while (busy !== 1'b0)
                @(negedge clk);

            Q = Q_mem[test_id];
            K = K_mem[test_id];
            V = V_mem[test_id];

            if ((^Q === 1'bx) ||
                (^K === 1'bx) ||
                (^V === 1'bx))
                $fatal(
                    1,
                    "Invalid input for test %0d",
                    test_id
                );

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            while (
                done !== 1'b1 &&
                cycles < MAX_CYCLES
            ) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (done !== 1'b1)
                $fatal(
                    1,
                    "TIMEOUT: Test %0d",
                    test_id
                );

            if (^O === 1'bx)
                $fatal(
                    1,
                    "Unknown output: Test %0d",
                    test_id
                );

            $fdisplay(output_file, "%0128h", O);

            $fdisplay(
                cycle_file,
                "%0d,%0d",
                test_id,
                cycles
            );

            $display(
                "Test %0d completed in %0d cycles",
                test_id,
                cycles
            );

            if (cycles < min_cycles)
                min_cycles = cycles;

            if (cycles > max_cycles)
                max_cycles = cycles;

            total_cycles = total_cycles + cycles;

            repeat (2) @(negedge clk);

        end

        $fclose(output_file);
        $fclose(cycle_file);

        $display(
            "========================================"
        );

        $display("RTL SIMULATION COMPLETE");

        $display(
            "Tests completed: %0d / %0d",
            NUM_TESTS,
            NUM_TESTS
        );

        $display(
            "Minimum cycles: %0d",
            min_cycles
        );

        $display(
            "Maximum cycles: %0d",
            max_cycles
        );

        $display(
            "Average cycles: %0f",
            real'(total_cycles) / NUM_TESTS
        );

        $display(
            "========================================"
        );

        $finish;

    end

    // Global simulation watchdog

    initial begin

        #(NUM_TESTS * (MAX_CYCLES + 20) * 10);

        $fatal(1, "Global simulation timeout");

    end

endmodule