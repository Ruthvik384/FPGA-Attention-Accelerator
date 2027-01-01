`timescale 1ns / 1ps

module tb_matrix_multiplier_f6;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    // ========================================
    // MATRIX MEMORY INTERFACE
    // ========================================

    reg wr_en = 0;

    reg [1:0] matrix_sel = 0;

    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;

    reg [4:0] query_row = 0;

    wire q_en;
    wire k_en;

    wire [4:0] q_addr;
    wire [4:0] k_addr;

    wire [63:0] q_data;
    wire [63:0] k_data;

    wire [1023:0] scores;
    wire [1023:0] ref_scores;

    wire done;
    wire busy;

    wire ref_done;
    wire ref_busy;

    reg [2047:0] Q;
    reg [2047:0] K;

    // ========================================
    // F6 BANKED MEMORY
    // ========================================

    matrix_memory_f6 mem (

        .clk(clk),

        .wr_en(wr_en),
        .matrix_sel(matrix_sel),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .q_en(q_en),
        .k_en(k_en),

        .q_addr(q_addr),
        .k_addr(k_addr),

        .q_data(q_data),
        .k_data(k_data),

        .v_en(1'b0),
        .v_group(3'b0),
        .v_col(3'b0),
        .v_data()

    );

    // ========================================
    // F6 MATRIX MULTIPLIER
    // ========================================

    matrix_multiplier_f6 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .query_row(query_row),

        .q_en(q_en),
        .k_en(k_en),

        .q_addr(q_addr),
        .k_addr(k_addr),

        .q_data(q_data),
        .k_data(k_data),

        .scores(scores),

        .done(done),
        .busy(busy)

    );

    // ========================================
    // F5 REFERENCE MULTIPLIER
    // ========================================

    matrix_multiplier_f5 ref5 (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q_row(Q[64*query_row+:64]),

        .K(K),

        .scores(ref_scores),

        .done(ref_done),
        .busy(ref_busy)

    );

    integer n, i, r, j, d;

    integer cycles;

    integer lat5, lat6;

    integer k_reads;

    integer a, b, expected;

    integer seed = 9461;

    initial begin

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("========================================");
        $display("F6 MEMORY-CONNECTED MAC8 VERIFICATION");
        $display("========================================");

        // ====================================
        // GENERATE 32 MATRIX TEST CASES
        // ====================================

        for (n = 0; n < 32; n = n + 1) begin

            for (i = 0; i < 256; i = i + 1) begin

                case (n)

                    // Zero input

                    0: begin

                        Q[8*i+:8] = 0;
                        K[8*i+:8] = 0;

                    end

                    // Identity-like input

                    1: begin

                        Q[8*i+:8] = (i/8%8 == i%8);

                        K[8*i+:8] = Q[8*i+:8];

                    end

                    // Maximum positive accumulation

                    2: begin

                        Q[8*i+:8] = -128;
                        K[8*i+:8] = -128;

                    end

                    // Negative accumulation

                    3: begin

                        Q[8*i+:8] = -128;
                        K[8*i+:8] = 127;

                    end

                    // Random signed INT8 values

                    default: begin

                        Q[8*i+:8] = $random(seed);

                        K[8*i+:8] = $random(seed);

                    end

                endcase

                // Write Q byte

                wr_en = 1;

                wr_addr = i;

                matrix_sel = 0;

                wr_data = Q[8*i+:8];

                @(negedge clk);

                // Write K byte

                matrix_sel = 1;

                wr_data = K[8*i+:8];

                @(negedge clk);

            end

            wr_en = 0;

            // =================================
            // PROCESS ALL 32 QUERY ROWS
            // =================================

            for (r = 0; r < 32; r = r + 1) begin

                query_row = r;

                if (
                    busy !== 0 ||
                    ref_busy !== 0
                )
                    $fatal(1, "Unexpected busy");

                start = 1;

                @(negedge clk);

                start = 0;

                cycles = 0;

                lat5 = 0;
                lat6 = 0;

                k_reads = 0;

                // =============================
                // MONITOR EXECUTION
                // =============================

                while (
                    (lat5 == 0 || lat6 == 0) &&
                    cycles < 100
                ) begin

                    if (k_en) begin

                        if (
                            k_addr !== k_reads[4:0] ||
                            k_reads >= 32
                        )
                            $fatal(1, "K address order");

                        k_reads = k_reads + 1;

                    end

                    @(negedge clk);

                    cycles = cycles + 1;

                    if (done)

                        lat6 = cycles;

                    if (ref_done)

                        lat5 = cycles;

                end

                // =============================
                // VERIFY LATENCY
                // =============================

                if (
                    lat5 != 37 ||
                    lat6 != 37 ||
                    k_reads != 32 ||
                    busy !== 0 ||
                    ref_busy !== 0
                )
                    $fatal(
                        1,
                        "Latency/read failure F5=%0d F6=%0d K=%0d",
                        lat5, lat6, k_reads
                    );

                // =============================
                // COMPARE F5 AND F6
                // =============================

                if (scores !== ref_scores)

                    $fatal(
                        1,
                        "F5 vs F6 mismatch case=%0d row=%0d",
                        n, r
                    );

                // =============================
                // INDEPENDENT INTEGER REFERENCE
                // =============================

                for (j = 0; j < 32; j = j + 1) begin

                    expected = 0;

                    for (d = 0; d < 8; d = d + 1)
                    begin

                        a = $signed(
                            Q[8*(8*r+d)+:8]
                        );

                        b = $signed(
                            K[8*(8*j+d)+:8]
                        );

                        expected = expected + a*b;

                    end

                    if (scores[32*j+:32] !== expected)

                        $fatal(
                            1,
                            "Reference mismatch case=%0d row=%0d key=%0d",
                            n, r, j
                        );

                end

                @(negedge clk);

                if (
                    done !== 0 ||
                    ref_done !== 0
                )
                    $fatal(1, "Done pulse failure");

            end

            if ((n+1)%8 == 0)

                $display(
                    "Completed %0d/32 matrices",
                    n+1
                );

        end

        $display("========================================");
        $display("F6 MEMORY-CONNECTED MAC8 VERIFICATION PASSED");
        $display("========================================");

        $display("Matrices: 32");

        $display("Query rows: 1024");

        $display("Scores verified: 32768");

        $display("Mismatches: 0");

        $display(
            "F5 row latency: %0d cycles",
            lat5
        );

        $display(
            "F6 row latency: %0d cycles",
            lat6
        );

        $display("========================================");

        $finish;

    end

endmodule