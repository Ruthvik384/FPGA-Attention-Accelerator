`timescale 1ns / 1ps

module tb_attention_regression_f5;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    wire [4095:0] O;

    wire done, busy, overflow;

    wire score_valid;
    wire scaled_valid;
    wire prob_valid;
    wire row_valid;

    wire [4:0] score_index;
    wire [4:0] scaled_index;
    wire [4:0] prob_index;
    wire [4:0] row_index;

    wire [1023:0] row_scores;
    wire [1023:0] row_scaled_scores;

    wire [543:0] row_probs;
    wire [127:0] row_output;

    // ========================================
    // F5 ATTENTION ACCELERATOR
    // ========================================

    attention_top_f5 dut (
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

        .score_valid(score_valid),
        .scaled_valid(scaled_valid),
        .prob_valid(prob_valid),
        .row_valid(row_valid),

        .score_row_index(score_index),
        .scaled_row_index(scaled_index),
        .prob_row_index(prob_index),
        .row_index(row_index),

        .row_scores(row_scores),
        .row_scaled_scores(row_scaled_scores),
        .row_probs(row_probs),
        .row_output(row_output)
    );

    // Full matrices for verification only

    reg [32767:0] scores;
    reg [32767:0] scaled_scores;
    reg [17407:0] P;
    reg [4095:0] captured_O;

    // ========================================
    // EXPONENTIAL LUT PROBE
    // ========================================

    reg [7:0] addr;
    wire [16:0] ev;

    exp_lut probe (
        .index(addr),
        .exp_value(ev)
    );

    integer fi, fo, fl;

    integer i, n, scan;
    integer cycles, count;

    integer ns, nx, np, ny;

    initial begin

        if (!$value$plusargs("CASES=%d", count))
            count = 1000;

        if (count < 1 || count > 1000)
            $fatal(1, "Invalid case count");

        // ====================================
        // OPEN INPUT AND OUTPUT FILES
        // ====================================

        fi = $fopen(
            "sim_output/f5_inputs.txt", "r"
        );

        fo = $fopen(
            "sim_output/f5_results.txt", "w"
        );

        fl = $fopen(
            "sim_output/f5_lut.txt", "w"
        );

        if (!fi || !fo || !fl)
            $fatal(1, "File open failed");

        // ====================================
        // EXPORT LUT CONTENTS
        // ====================================

        for (i = 0; i <= 128; i = i + 1) begin

            addr = i;

            #1;

            if (^ev === 1'bx)
                $fatal(1, "Unknown LUT value");

            $fdisplay(fl, "%0d %0d", i, ev);

        end

        $fclose(fl);

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("========================================");
        $display("F5 ATTENTION REGRESSION SIMULATION");
        $display("========================================");

        // ====================================
        // PROCESS ALL TEST CASES
        // ====================================

        for (n = 0; n < count; n = n + 1) begin

            scan = $fscanf(
                fi,
                "%h %h %h",
                Q, K, V
            );

            if (scan != 3)
                $fatal(
                    1,
                    "Missing input case %0d",
                    n
                );

            if (busy !== 0)
                $fatal(1, "Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            ns = 0;
            nx = 0;
            np = 0;
            ny = 0;

            // =================================
            // CAPTURE INDEPENDENT PIPELINE STAGES
            // =================================

            while (done !== 1 && cycles < 7000) begin

                @(negedge clk);

                cycles = cycles + 1;

                // Matrix multiplication scores

                if (score_valid) begin

                    if (
                        ns >= 32 ||
                        score_index !== ns[4:0]
                    )
                        $fatal(
                            1,
                            "Score row order error"
                        );

                    scores[1024*ns+:1024] =
                        row_scores;

                    ns = ns + 1;

                end

                // Scaled scores

                if (scaled_valid) begin

                    if (
                        nx >= 32 ||
                        scaled_index !== nx[4:0]
                    )
                        $fatal(
                            1,
                            "Scaled row order error"
                        );

                    scaled_scores[1024*nx+:1024] =
                        row_scaled_scores;

                    nx = nx + 1;

                end

                // Softmax probabilities

                if (prob_valid) begin

                    if (
                        np >= 32 ||
                        prob_index !== np[4:0]
                    )
                        $fatal(
                            1,
                            "Probability row order error"
                        );

                    P[544*np+:544] =
                        row_probs;

                    np = np + 1;

                end

                // Final attention output

                if (row_valid) begin

                    if (
                        ny >= 32 ||
                        row_index !== ny[4:0]
                    )
                        $fatal(
                            1,
                            "Output row order error"
                        );

                    captured_O[128*ny+:128] =
                        row_output;

                    ny = ny + 1;

                end

            end

            // =================================
            // VERIFY COMPLETION AND LATENCY
            // =================================

            if (
                done !== 1 ||
                busy !== 0 ||
                cycles != 2370 ||
                ns != 32 ||
                nx != 32 ||
                np != 32 ||
                ny != 32
            )
                $fatal(
                    1,
                    "Handshake/latency failure case %0d",
                    n
                );

            if (
                ^{
                    scores,
                    scaled_scores,
                    P,
                    O,
                    overflow
                } === 1'bx ||
                O !== captured_O
            )
                $fatal(
                    1,
                    "Invalid result case %0d",
                    n
                );

            // =================================
            // EXPORT RESULTS
            // =================================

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

            if (
                (n+1)%100 == 0 ||
                n+1 == count
            )
                $display(
                    "Completed %0d/%0d cases",
                    n+1, count
                );

            @(negedge clk);

            if (done !== 0)
                $fatal(1, "Done pulse failure");

        end

        $fclose(fi);
        $fclose(fo);

        $display("========================================");
        $display("F5 REGRESSION SIMULATION COMPLETE");
        $display("========================================");

        $display("Cases: %0d", count);

        $display(
            "Latency: %0d cycles",
            cycles
        );

        $display("========================================");

        $finish;

    end

endmodule