`timescale 1ns / 1ps

module tb_attention_regression_f1;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [511:0] Q = 0;
    reg [511:0] K = 0;
    reg [511:0] V = 0;

    wire [1023:0] O;

    wire [2047:0] scores;
    wire [2047:0] scaled_scores;

    wire [1087:0] P;

    wire done;
    wire busy;
    wire overflow;

    // FULL ATTENTION ACCELERATOR

    attention_top_f1 dut (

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

    // EXPONENTIAL LUT

    reg [7:0] addr;

    wire [16:0] ev;

    exp_lut probe (
        .index(addr),
        .exp_value(ev)
    );

    integer fi, fo, fl;
    integer i, n, scan, cycles;

    initial begin

        fi = $fopen(
            "sim_output/f1_inputs.txt", "r"
        );

        fo = $fopen(
            "sim_output/f1_results.txt", "w"
        );

        fl = $fopen(
            "sim_output/f1_lut.txt", "w"
        );

        if (!fi || !fo || !fl)
            $fatal(1, "File open failed");

        // Export exponential LUT values

        for (i = 0; i <= 128; i = i + 1) begin

            addr = i;

            #1;

            if (^ev === 1'bx)
                $fatal(1, "Unknown LUT");

            $fdisplay(fl, "%0d %0d", i, ev);

        end

        $fclose(fl);

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("========================================");

        $display("F1 FULL ATTENTION REGRESSION");

        $display("========================================");

        // 1000 FULL ATTENTION TRANSACTIONS

        for (n = 0; n < 1000; n = n + 1) begin

            scan = $fscanf(fi, "%h %h %h", Q, K, V);

            if (scan != 3)
                $fatal(1, "Missing input %0d", n);

            if (busy !== 0)
                $fatal(1, "Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            while (done !== 1 && cycles < 1000) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (done !== 1 ||
                busy !== 0 ||
                cycles != 482)

                $fatal(1,
                    "Handshake/latency failure case %0d", n);

            if (^{scores, scaled_scores,
                  P, O, overflow} === 1'bx)

                $fatal(1, "Unknown result case %0d", n);

            // Save complete accelerator results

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

            if ((n+1) % 100 == 0)

                $display(
                    "Completed %0d/1000 cases",
                    n+1
                );

            @(negedge clk);

            if (done !== 0)
                $fatal(1, "Done pulse failure");

        end

        $fclose(fi);

        $fclose(fo);

        $display("========================================");

        $display("F1 REGRESSION SIMULATION COMPLETE");

        $display("========================================");

        $finish;

    end

endmodule


