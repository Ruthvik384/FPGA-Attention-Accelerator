`timescale 1ns / 1ps

module tb_attention_top_f6;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg wr_en = 0;

    always #5 clk = ~clk;

    reg [1:0] matrix_sel = 0;

    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;

    reg [2047:0] Q;
    reg [2047:0] K;
    reg [2047:0] V;

    wire [4095:0] O5;

    wire [1:0] done;
    wire [1:0] busy;
    wire [1:0] overflow;

    wire [1:0] sv;
    wire [1:0] xv;
    wire [1:0] pv;
    wire [1:0] yv;

    wire [4:0] si [0:1];
    wire [4:0] xi [0:1];
    wire [4:0] pi [0:1];
    wire [4:0] yi [0:1];

    wire [1023:0] S [0:1];
    wire [1023:0] X [0:1];

    wire [543:0] P [0:1];

    wire [127:0] Y [0:1];

    // ========================================
    // F5 REFERENCE ARCHITECTURE
    // ========================================

    attention_top_f5 ref5 (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O5),

        .done(done[0]),
        .busy(busy[0]),

        .overflow(overflow[0]),

        .score_valid(sv[0]),
        .scaled_valid(xv[0]),
        .prob_valid(pv[0]),
        .row_valid(yv[0]),

        .score_row_index(si[0]),
        .scaled_row_index(xi[0]),
        .prob_row_index(pi[0]),
        .row_index(yi[0]),

        .row_scores(S[0]),
        .row_scaled_scores(X[0]),

        .row_probs(P[0]),
        .row_output(Y[0])

    );

    // ========================================
    // F6 MEMORY-BASED ARCHITECTURE
    // ========================================

    attention_top_f6 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .wr_en(wr_en),

        .matrix_sel(matrix_sel),

        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .done(done[1]),
        .busy(busy[1]),

        .overflow(overflow[1]),

        .score_valid(sv[1]),
        .scaled_valid(xv[1]),
        .prob_valid(pv[1]),
        .row_valid(yv[1]),

        .score_row_index(si[1]),
        .scaled_row_index(xi[1]),
        .prob_row_index(pi[1]),
        .row_index(yi[1]),

        .row_scores(S[1]),
        .row_scaled_scores(X[1]),

        .row_probs(P[1]),
        .row_output(Y[1])

    );

    // ========================================
    // VERIFICATION STORAGE
    // NOT PART OF SYNTHESIZED DESIGN
    // ========================================

    reg [32767:0] capS [0:1];

    reg [32767:0] capX [0:1];

    reg [17407:0] capP [0:1];

    reg [4095:0] capY [0:1];

    integer ns [0:1];
    integer nx [0:1];
    integer np [0:1];
    integer ny [0:1];

    integer lat [0:1];

    integer n, i, t;

    integer cycles;
    integer count;
    integer overlap;

    integer seed = 8471;

    initial begin

        if (!$value$plusargs("CASES=%d", count))

            count = 100;

        if (count < 1)

            $fatal(1, "Invalid count");

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("========================================");
        $display("F5 VS F6 FULL ATTENTION VERIFICATION");
        $display("========================================");

        for (n = 0; n < count; n = n + 1)
        begin

            // =================================
            // GENERATE TEST MATRICES
            // =================================

            for (i = 0; i < 256; i = i + 1)
            begin

                case (n%5)

                    // Equal scores

                    0: begin

                        Q[8*i+:8] = 0;

                        K[8*i+:8] = 0;

                    end

                    // Identity-like inputs

                    1: begin

                        Q[8*i+:8] =

                            (i/8%8 == i%8);

                        K[8*i+:8] =

                            Q[8*i+:8];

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

                    // Random test values

                    4: begin

                        Q[8*i+:8] = $random(seed);

                        K[8*i+:8] = $random(seed);

                    end

                endcase

                V[8*i+:8] = $random(seed);

                // =============================
                // LOAD Q MEMORY
                // =============================

                wr_en = 1;

                wr_addr = i;

                matrix_sel = 0;

                wr_data = Q[8*i+:8];

                @(negedge clk);

                // =============================
                // LOAD K MEMORY
                // =============================

                matrix_sel = 1;

                wr_data = K[8*i+:8];

                @(negedge clk);

                // =============================
                // LOAD V MEMORY
                // =============================

                matrix_sel = 2;

                wr_data = V[8*i+:8];

                @(negedge clk);

            end

            wr_en = 0;

            if (busy !== 2'b00)

                $fatal(1, "Unexpected busy");

            for (t = 0; t < 2; t = t + 1)
            begin

                ns[t] = 0;
                nx[t] = 0;
                np[t] = 0;
                ny[t] = 0;

                lat[t] = 0;

            end

            // =================================
            // START BOTH ARCHITECTURES
            // =================================

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            overlap = 0;

            Q = 0;
            K = 0;
            V = 0;

            // Attempt a prohibited write
            // while F6 is computing.

            wr_en = 1;

            matrix_sel = 2;

            wr_addr = 0;

            wr_data = 8'h55;

            // =================================
            // CAPTURE PIPELINE OUTPUTS
            // =================================

            while (
                (lat[0] == 0 || lat[1] == 0) &&
                cycles < 8000
            ) begin

                @(negedge clk);

                cycles = cycles + 1;

                wr_en = 0;

                for (t = 0; t < 2; t = t + 1)
                begin

                    // Matrix scores

                    if (sv[t]) begin

                        if (
                            ns[t] >= 32 ||
                            si[t] !== ns[t][4:0]
                        )

                            $fatal(1, "Score row order");

                        capS[t][1024*ns[t]+:1024]
                            = S[t];

                        ns[t] = ns[t] + 1;

                    end

                    // Scaled scores

                    if (xv[t]) begin

                        if (
                            nx[t] >= 32 ||
                            xi[t] !== nx[t][4:0]
                        )

                            $fatal(1, "Scale row order");

                        capX[t][1024*nx[t]+:1024]
                            = X[t];

                        nx[t] = nx[t] + 1;

                    end

                    // Softmax probabilities

                    if (pv[t]) begin

                        if (
                            np[t] >= 32 ||
                            pi[t] !== np[t][4:0]
                        )

                            $fatal(
                                1,
                                "Probability row order"
                            );

                        capP[t][544*np[t]+:544]
                            = P[t];

                        np[t] = np[t] + 1;

                    end

                    // Final output rows

                    if (yv[t]) begin

                        if (
                            ny[t] >= 32 ||
                            yi[t] !== ny[t][4:0]
                        )

                            $fatal(1, "Output row order");

                        capY[t][128*ny[t]+:128]
                            = Y[t];

                        ny[t] = ny[t] + 1;

                    end

                    // Completion

                    if (done[t]) begin

                        if (
                            lat[t] != 0 ||
                            busy[t] !== 0 ||
                            ny[t] != 32
                        )

                            $fatal(1, "Done error");

                        lat[t] = cycles;

                    end

                end

                // Verify simultaneous stage operation

                if (
                    dut.m_busy &&
                    dut.s_busy &&
                    dut.p_busy &&
                    dut.v_busy
                )

                    overlap = overlap + 1;

            end

            // =================================
            // VERIFY LATENCY
            // =================================

            if (
                lat[0] != 2370 ||
                lat[1] != 2402 ||
                overlap == 0
            )

                $fatal(
                    1,
                    "Latency/overlap failure F5=%0d F6=%0d overlap=%0d",
                    lat[0], lat[1], overlap
                );

            // =================================
            // VERIFY ROW COUNTS
            // =================================

            for (t = 0; t < 2; t = t + 1)
            begin

                if (
                    ns[t] != 32 ||
                    nx[t] != 32 ||
                    np[t] != 32 ||
                    ny[t] != 32
                )

                    $fatal(1, "Missing rows");

                if (
                    ^{
                        capS[t],
                        capX[t],
                        capP[t],
                        capY[t],
                        overflow[t]
                    } === 1'bx
                )

                    $fatal(1, "Unknown result");

            end

            // =================================
            // BIT-EXACT COMPARISON
            // =================================

            if (capS[0] !== capS[1])

                $fatal(
                    1,
                    "Score mismatch case=%0d",
                    n
                );

            if (capX[0] !== capX[1])

                $fatal(
                    1,
                    "Scaling mismatch case=%0d",
                    n
                );

            if (capP[0] !== capP[1])

                $fatal(
                    1,
                    "Probability mismatch case=%0d",
                    n
                );

            if (
                capY[0] !== capY[1] ||
                O5 !== capY[0]
            )

                $fatal(
                    1,
                    "Output mismatch case=%0d",
                    n
                );

            if (overflow[0] !== overflow[1])

                $fatal(1, "Overflow mismatch");

            if (n == 0)

                $display(
                    "First case: F5=%0d F6=%0d all-stage overlap=%0d",
                    lat[0], lat[1], overlap
                );

            @(negedge clk);

            if (done !== 2'b00)

                $fatal(1, "Done pulse failure");

            if ((n+1)%10 == 0 || n+1 == count)

                $display(
                    "Completed %0d/%0d cases",
                    n+1, count
                );

        end

        $display("========================================");
        $display("F6 FULL ATTENTION BIT-EXACT VERIFICATION PASSED");
        $display("========================================");

        $display("Cases: %0d", count);

        $display(
            "Scores: %0d, mismatches: 0",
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
            "F5 latency: %0d cycles",
            lat[0]
        );

        $display(
            "F6 latency: %0d cycles",
            lat[1]
        );

        $display(
            "Cycle overhead: %0.2f%%",
            100.0*(lat[1]-lat[0])/lat[0]
        );

        $display("========================================");

        $finish;

    end

endmodule