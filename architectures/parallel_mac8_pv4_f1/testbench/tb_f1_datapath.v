`timescale 1ns / 1ps

module tb_f1_datapath;

    reg clk = 0;
    reg rst_n = 0;

    reg start_s = 0;
    reg start_v = 0;

    always #5 clk = ~clk;

    // Scaling signals

    reg [2047:0] scores = 0;

    wire [2047:0] scaled_scores;

    wire overflow;
    wire done_s, busy_s;

    scaling_unit_f1 sc (
        clk,
        rst_n,
        start_s,
        scores,
        scaled_scores,
        overflow,
        done_s,
        busy_s
    );

    // Value multiplication signals

    reg [1087:0] P = 0;

    reg [511:0] V = 0;

    wire [1023:0] O;

    wire done_v, busy_v;

    attention_value_multiplier_f1 pv (
        clk,
        rst_n,
        start_v,
        P,
        V,
        O,
        done_v,
        busy_v
    );

    integer n, i, j, r, c;
    integer seed, s;

    integer expected, actual;

    integer cycles_s, cycles_v;

    integer p [0:63];
    integer v [0:63];

    integer expected_overflow;

    reg signed [63:0] raw;

    initial begin

        repeat (3) @(negedge clk);

        rst_n = 1;

        seed = 731;

        for (n = 0; n < 100; n = n + 1) begin

            expected_overflow = 0;

            // Generate test vectors

            for (i = 0; i < 64; i = i + 1) begin

                s = ($random(seed) % 131073);

                if (n == 0)
                    s = i - 32;

                if (n == 1)
                    s = 131072;

                if (n == 2)
                    s = -130048;

                scores[32*i+:32] = s;

                p[i] = $random(seed) & 65535;

                v[i] = ($random(seed) & 255) - 128;

                if (n == 0) begin
                    p[i] = 8192;
                    v[i] = i - 32;
                end

                if (n == 1) begin
                    p[i] = 65536;
                    v[i] = -128;
                end

                if (n == 2) begin
                    p[i] = 65536;
                    v[i] = 127;
                end

                P[17*i+:17] = p[i];
                V[8*i+:8] = v[i];

            end

            // ==============================
            // SCALING VERIFICATION
            // ==============================

            start_s = 1;

            @(negedge clk);

            start_s = 0;
            cycles_s = 0;

            while (done_s !== 1 && cycles_s < 200) begin

                @(negedge clk);

                cycles_s = cycles_s + 1;

            end

            if (done_s !== 1 || cycles_s != 68)
                $fatal(1, "Scaling latency %0d", cycles_s);

            for (i = 0; i < 64; i = i + 1) begin

                raw = $signed(scores[32*i+:32]);

                raw = raw * 23170;

                if (raw > 64'sd2147483647) begin

                    expected = 32'h7fffffff;

                    expected_overflow = 1;

                end else if (raw < -64'sd2147483648) begin

                    expected = 32'h80000000;

                    expected_overflow = 1;

                end else begin

                    expected = raw;

                end

                if ((^scaled_scores[32*i+:32]) === 1'bx)
                    $fatal(1, "Unknown scaled score");

                actual = $signed(scaled_scores[32*i+:32]);

                if (actual != expected)
                    $fatal(1,
                        "Scale mismatch case %0d index %0d",
                        n, i);

            end

            if (overflow !== expected_overflow[0])
                $fatal(1, "Overflow flag mismatch");

            // ==============================
            // PV4 VERIFICATION
            // ==============================

            start_v = 1;

            @(negedge clk);

            start_v = 0;
            cycles_v = 0;

            while (done_v !== 1 && cycles_v < 200) begin

                @(negedge clk);

                cycles_v = cycles_v + 1;

            end

            if (done_v !== 1 || cycles_v != 132)
                $fatal(1, "PV latency %0d", cycles_v);

            for (r = 0; r < 8; r = r + 1) begin

                for (c = 0; c < 8; c = c + 1) begin

                    raw = 0;

                    for (j = 0; j < 8; j = j + 1) begin

                        raw = raw + p[8*r+j] * v[8*j+c];

                    end

                    expected = (raw + 32768) >>> 16;

                    if ((^O[16*(8*r+c)+:16]) === 1'bx)
                        $fatal(1, "Unknown output");

                    actual = $signed(
                        O[16*(8*r+c)+:16]
                    );

                    if (actual != expected)
                        $fatal(1,
                            "PV mismatch case %0d row %0d column %0d actual %0d expected %0d",
                            n, r, c, actual, expected);

                end

            end

            @(negedge clk);

        end

        $display("VERIFICATION PASSED");

        $display(
            "Scaling: 6400 values, 0 mismatches, %0d cycles",
            cycles_s
        );

        $display(
            "PV4: 6400 values, 0 mismatches, %0d cycles",
            cycles_v
        );

        $display("Overflow flags: 100/100 passed");

        $finish;

    end

endmodule
