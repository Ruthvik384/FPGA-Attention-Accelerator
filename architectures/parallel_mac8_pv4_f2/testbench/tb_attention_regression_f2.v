`timescale 1ns / 1ps

module tb_attention_regression_f2;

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
    // EXPONENTIAL LUT PROBE
    // =========================================

    reg [7:0] addr;

    wire [16:0] ev;

    exp_lut probe (

        .index(addr),

        .exp_value(ev)

    );

    // =========================================
    // FILE HANDLING VARIABLES
    // =========================================

    integer fi;
    integer fo;
    integer fl;

    integer i;
    integer n;

    integer scan;
    integer cycles;
    integer count;

    // =========================================
    // MAIN TEST PROCEDURE
    // =========================================

    initial begin

        count = 1000;

        if ($value$plusargs("CASES=%d", count))
        begin

            if (count < 1 || count > 1000)

                $fatal(1, "Invalid case count");

        end

        $display(
            "=========================================="
        );

        $display(
            " F2 ATTENTION ACCURACY REGRESSION"
        );

        $display(
            "=========================================="
        );

        $display(
            "Number of test cases: %0d",
            count
        );

        // Open input and output files.

        fi = $fopen(

            "sim_output/f2_inputs.txt",

            "r"

        );

        fo = $fopen(

            "sim_output/f2_results.txt",

            "w"

        );

        fl = $fopen(

            "sim_output/f2_lut.txt",

            "w"

        );

        if (!fi || !fo || !fl)

            $fatal(1, "File open failed");

        // =====================================
        // EXPORT EXPONENTIAL LUT
        // =====================================

        for (i = 0; i <= 128; i = i + 1)
        begin

            addr = i;

            #1;

            if (^ev === 1'bx)

                $fatal(1, "Unknown LUT");

            $fdisplay(

                fl,

                "%0d %0d",

                i,
                ev

            );

        end

        $fclose(fl);

        repeat (3) @(negedge clk);

        rst_n = 1;

        // =====================================
        // RUN ALL TEST CASES
        // =====================================

        for (n = 0; n < count; n = n + 1)
        begin

            // Read packed Q, K and V matrices.

            scan = $fscanf(

                fi,

                "%h %h %h",

                Q,
                K,
                V

            );

            if (scan != 3)

                $fatal(
                    1,
                    "Missing input %0d",
                    n
                );

            if (busy !== 0)

                $fatal(
                    1,
                    "Unexpected busy"
                );

            // Start accelerator.

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Wait for completion.

            while (
                done !== 1 &&
                cycles < 2000
            )
            begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            // Verify latency and handshake.

            if (
                done !== 1 ||
                busy !== 0 ||
                cycles != 1618
            )

                $fatal(

                    1,

                    "Handshake/latency failure case %0d",

                    n

                );

            // Detect undefined output values.

            if (
                ^{
                    scores,
                    scaled_scores,
                    P,
                    O,
                    overflow
                } === 1'bx
            )

                $fatal(

                    1,

                    "Unknown result case %0d",

                    n

                );

            // Export all intermediate results.

            $fdisplay(

                fo,

                "%0d %0d %0d %h %h %h %h",

                n,
                cycles,
                overflow,
                scores,
                scaled_scores,
                P,
                O

            );

            // Display progress.

            if (
                (n+1)%100 == 0 ||
                n+1 == count
            )

                $display(

                    "Completed %0d/%0d cases",

                    n+1,
                    count

                );

            @(negedge clk);

            if (done !== 0)

                $fatal(
                    1,
                    "Done pulse failure"
                );

        end

        $fclose(fi);

        $fclose(fo);

        $display(
            "=========================================="
        );

        $display(
            " F2 REGRESSION SIMULATION COMPLETE"
        );

        $display(
            "=========================================="
        );

        $finish;

    end

endmodule