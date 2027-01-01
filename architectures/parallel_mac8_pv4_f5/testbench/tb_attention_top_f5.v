`timescale 1ns / 1ps

module tb_attention_top_f5;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    wire [4095:0] O4, O5;

    wire done4, busy4, ov4;
    wire done5, busy5, ov5;

    wire valid4;
    wire [4:0] idx4;

    wire sv, xv, pv, yv;

    wire [4:0] si, xi, pi, yi;

    wire [1023:0] S4, X4, S5, X5;
    wire [543:0] P4, P5;
    wire [127:0] Y4, Y5;

    // ========================================
    // F4 REFERENCE ARCHITECTURE
    // ========================================

    attention_top_f4 ref4 (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O4),
        .done(done4),
        .busy(busy4),
        .overflow(ov4),

        .row_index(idx4),
        .row_valid(valid4),

        .row_scores(S4),
        .row_scaled_scores(X4),
        .row_probs(P4),
        .row_output(Y4)
    );

    // ========================================
    // F5 PIPELINED ARCHITECTURE
    // ========================================

    attention_top_f5 dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O5),
        .done(done5),
        .busy(busy5),
        .overflow(ov5),

        .score_valid(sv),
        .scaled_valid(xv),
        .prob_valid(pv),
        .row_valid(yv),

        .score_row_index(si),
        .scaled_row_index(xi),
        .prob_row_index(pi),
        .row_index(yi),

        .row_scores(S5),
        .row_scaled_scores(X5),
        .row_probs(P5),
        .row_output(Y5)
    );

    // Full matrices for verification only.
    // These registers are NOT synthesized.

    reg [32767:0] sr4, xr4;
    reg [32767:0] sr5, xr5;

    reg [17407:0] pr4, pr5;

    reg [4095:0] yr4, yr5;

    integer n, i, count;
    integer cycles;
    integer lat4, lat5;
    integer ref_lat5;

    integer c4;
    integer cs, cx, cp, cy;
    integer overlap;

    integer seed = 8471;

    initial begin

        if (!$value$plusargs("CASES=%d", count))
            count = 100;

        if (count < 1)
            $fatal(1, "Invalid case count");

        ref_lat5 = 0;

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("============================================");
        $display("F4 vs F5 PIPELINED BIT-EXACT VERIFICATION");
        $display("============================================");

        for (n = 0; n < count; n = n + 1) begin

            // ====================================
            // GENERATE TEST MATRICES
            // ====================================

            for (i = 0; i < 256; i = i + 1) begin

                case (n % 5)

                    // Equal scores

                    0: begin
                        Q[8*i+:8] = 0;
                        K[8*i+:8] = 0;
                    end

                    // Identity-like inputs

                    1: begin
                        Q[8*i+:8] = (i/8%8 == i%8);
                        K[8*i+:8] = (i/8%8 == i%8);
                    end

                    // Positive overflow stress

                    2: begin
                        Q[8*i+:8] = -128;
                        K[8*i+:8] = -128;
                    end

                    // Negative extreme values

                    3: begin
                        Q[8*i+:8] = -128;
                        K[8*i+:8] = 127;
                    end

                    // Random signed INT8 inputs

                    4: begin
                        Q[8*i+:8] =
                            ($random(seed) & 255) - 128;

                        K[8*i+:8] =
                            ($random(seed) & 255) - 128;
                    end

                endcase

                V[8*i+:8] =
                    ($random(seed) & 255) - 128;

            end

            if (busy4 !== 0 || busy5 !== 0)
                $fatal(1, "Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            // Verify that both designs captured
            // their input matrices correctly.

            Q = 0;
            K = 0;
            V = 0;

            cycles = 0;

            lat4 = 0;
            lat5 = 0;

            c4 = 0;

            cs = 0;
            cx = 0;
            cp = 0;
            cy = 0;

            overlap = 0;

            // ====================================
            // RUN BOTH ARCHITECTURES
            // ====================================

            while (
                (lat4 == 0 || lat5 == 0) &&
                cycles < 8000
            ) begin

                @(negedge clk);

                cycles = cycles + 1;

                // Capture F4 completed rows

                if (valid4) begin

                    if (c4 >= 32 || idx4 !== c4[4:0])
                        $fatal(1, "F4 row sequence error");

                    sr4[1024*c4+:1024] = S4;
                    xr4[1024*c4+:1024] = X4;
                    pr4[544*c4+:544] = P4;
                    yr4[128*c4+:128] = Y4;

                    c4 = c4 + 1;

                end

                // Capture F5 matrix scores

                if (sv) begin

                    if (cs >= 32 || si !== cs[4:0])
                        $fatal(1, "F5 score row order");

                    sr5[1024*cs+:1024] = S5;

                    cs = cs + 1;

                end

                // Capture F5 scaled scores

                if (xv) begin

                    if (cx >= 32 || xi !== cx[4:0])
                        $fatal(1, "F5 scale row order");

                    xr5[1024*cx+:1024] = X5;

                    cx = cx + 1;

                end

                // Capture F5 probabilities

                if (pv) begin

                    if (cp >= 32 || pi !== cp[4:0])
                        $fatal(1, "F5 probability row order");

                    pr5[544*cp+:544] = P5;

                    cp = cp + 1;

                end

                // Capture F5 output rows

                if (yv) begin

                    if (cy >= 32 || yi !== cy[4:0])
                        $fatal(1, "F5 output row order");

                    yr5[128*cy+:128] = Y5;

                    cy = cy + 1;

                end

                // Count cycles where all four stages
                // are processing rows simultaneously.

                if (
                    dut.m_busy &&
                    dut.s_busy &&
                    dut.p_busy &&
                    dut.v_busy
                )
                    overlap = overlap + 1;

                // F4 completion

                if (done4) begin

                    if (lat4 != 0 || busy4 !== 0)
                        $fatal(1, "F4 done error");

                    lat4 = cycles;

                end

                // F5 completion

                if (done5) begin

                    if (lat5 != 0 || busy5 !== 0)
                        $fatal(1, "F5 done error");

                    lat5 = cycles;

                    if (cy != 32)
                        $fatal(1, "Early F5 done");

                end

            end

            // ====================================
            // VERIFY LATENCY AND ROW COUNTS
            // ====================================

            if (
                lat4 != 6400 ||
                lat5 == 0 ||
                lat5 >= lat4 ||
                c4 != 32 ||
                cs != 32 ||
                cx != 32 ||
                cp != 32 ||
                cy != 32
            )
                $fatal(
                    1,
                    "Latency/count failure: F4=%0d F5=%0d",
                    lat4, lat5
                );

            if (ref_lat5 == 0)
                ref_lat5 = lat5;

            if (lat5 != ref_lat5)
                $fatal(1, "F5 variable latency");

            // Check for undefined results

            if (
                ^{
                    sr4, xr4, pr4, yr4, O4, ov4,
                    sr5, xr5, pr5, yr5, O5, ov5
                } === 1'bx
            )
                $fatal(1, "Unknown result");

            // ====================================
            // BIT-EXACT COMPARISONS
            // ====================================

            if (sr4 !== sr5)
                $fatal(
                    1,
                    "Score mismatch case %0d",
                    n
                );

            if (xr4 !== xr5)
                $fatal(
                    1,
                    "Scale mismatch case %0d",
                    n
                );

            if (pr4 !== pr5)
                $fatal(
                    1,
                    "Probability mismatch case %0d",
                    n
                );

            if (
                yr4 !== yr5 ||
                O4 !== O5 ||
                O5 !== yr5 ||
                O4 !== yr4
            )
                $fatal(
                    1,
                    "Output mismatch case %0d",
                    n
                );

            if (ov4 !== ov5)
                $fatal(1, "Overflow mismatch");

            if (overlap == 0)
                $fatal(
                    1,
                    "No four-stage overlap observed"
                );

            if (n == 0) begin

                $display(
                    "First case: F4=%0d F5=%0d",
                    lat4, lat5
                );

                $display(
                    "All-stage overlap: %0d cycles",
                    overlap
                );

            end

            @(negedge clk);

            if (done4 !== 0 || done5 !== 0)
                $fatal(1, "Done pulse error");

            if ((n+1)%10 == 0 || n+1 == count)
                $display(
                    "Completed %0d/%0d cases",
                    n+1, count
                );

        end

        $display("============================================");
        $display("F5 BIT-EXACT VERIFICATION PASSED");
        $display("============================================");

        $display("Cases: %0d", count);

        $display(
            "Scores verified: %0d, mismatches: 0",
            count*1024
        );

        $display(
            "Scaled scores: %0d, mismatches: 0",
            count*1024
        );

        $display(
            "Probabilities: %0d, mismatches: 0",
            count*1024
        );

        $display(
            "Outputs: %0d, mismatches: 0",
            count*256
        );

        $display(
            "Overflow agreement: %0d/%0d",
            count, count
        );

        $display(
            "F4 latency: %0d cycles",
            lat4
        );

        $display(
            "F5 latency: %0d cycles",
            lat5
        );

        $display(
            "Cycle reduction: %0.2f%%",
            100.0*(lat4-lat5)/lat4
        );

        $display(
            "Cycle speedup: %0.3fx",
            1.0*lat4/lat5
        );

        $display("============================================");

        $finish;

    end

endmodule