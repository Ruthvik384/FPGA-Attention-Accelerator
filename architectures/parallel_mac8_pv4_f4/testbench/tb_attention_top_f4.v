`timescale 1ns / 1ps

module tb_attention_top_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    // F3 and F4 outputs
    wire [4095:0] O3, O4;

    wire done3, busy3, overflow3;
    wire done4, busy4, overflow4;

    // F3 full intermediate matrices
    wire [32767:0] S3, X3;
    wire [17407:0] P3;

    // F4 row-wise intermediate signals
    wire [4:0] row_index;
    wire row_valid;

    wire [1023:0] S4, X4;
    wire [543:0] P4;
    wire [127:0] Y4;

    // F3 baseline
    attention_top_f3 baseline (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O3),

        .done(done3),
        .busy(busy3),
        .overflow(overflow3),

        .scores(S3),
        .scaled_scores(X3),
        .P(P3)

    );

    // F4 proposed design
    attention_top_f4 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(O4),

        .done(done4),
        .busy(busy4),
        .overflow(overflow4),

        .row_index(row_index),
        .row_valid(row_valid),

        .row_scores(S4),
        .row_scaled_scores(X4),
        .row_probs(P4),
        .row_output(Y4)

    );

    // Reconstruct streamed matrices
    // These exist ONLY in the testbench.
    reg [32767:0] S_capture;
    reg [32767:0] X_capture;
    reg [17407:0] P_capture;
    reg [4095:0] Y_capture;

    integer n, i, cycles;
    integer lat3, lat4, rows;

    integer seed = 8471;
    integer count;

    initial begin

        if(!$value$plusargs("CASES=%d",count))
            count = 100;

        if(count < 1)
            $fatal(1,"Invalid case count");

        repeat(3) @(negedge clk);

        rst_n = 1;

        $display("========================================");
        $display("F3 vs F4 BIT-EXACT VERIFICATION");
        $display("========================================");

        for(n=0; n<count; n=n+1) begin

            // Generate identical inputs
            for(i=0; i<256; i=i+1) begin

                case(n%5)

                    // Equal scores
                    0: begin

                        Q[8*i+:8] = 0;
                        K[8*i+:8] = 0;

                    end

                    // Repeated identity vectors
                    1: begin

                        Q[8*i+:8] =
                            (i/8%8 == i%8);

                        K[8*i+:8] =
                            (i/8%8 == i%8);

                    end

                    // Positive overflow stress
                    2: begin

                        Q[8*i+:8] = -128;
                        K[8*i+:8] = -128;

                    end

                    // Negative overflow stress
                    3: begin

                        Q[8*i+:8] = -128;
                        K[8*i+:8] = 127;

                    end

                    // Random INT8 inputs
                    4: begin

                        Q[8*i+:8] =
                            ($random(seed)&255)-128;

                        K[8*i+:8] =
                            ($random(seed)&255)-128;

                    end

                endcase

                V[8*i+:8] =
                    ($random(seed)&255)-128;

            end

            // Start both accelerators
            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;
            lat3 = 0;
            lat4 = 0;
            rows = 0;

            // Confirm input capture
            Q = 0;
            K = 0;
            V = 0;

            // Wait for both accelerators
            while((lat3==0 || lat4==0)
                  && cycles<8000) begin

                @(negedge clk);

                cycles = cycles + 1;

                // Capture every completed F4 row
                if(row_valid) begin

                    if(row_index !== rows[4:0]
                       || rows >= 32)

                        $fatal(1,
                            "Wrong row sequence");

                    S_capture[1024*rows+:1024]
                        = S4;

                    X_capture[1024*rows+:1024]
                        = X4;

                    P_capture[544*rows+:544]
                        = P4;

                    Y_capture[128*rows+:128]
                        = Y4;

                    rows = rows + 1;

                end

                if(done3)
                    lat3 = cycles;

                if(done4)
                    lat4 = cycles;

            end

            // Verify deterministic latency
            if(lat3 != 5842 ||
               lat4 != 6400 ||
               rows != 32)

                $fatal(1,
                    "Latency/row count: %0d %0d %0d",
                    lat3,lat4,rows);

            // Compare attention scores
            if((^S_capture) === 1'bx ||
               S_capture !== S3)

                $fatal(1,
                    "Score mismatch case %0d",n);

            // Compare scaled scores
            if((^X_capture) === 1'bx ||
               X_capture !== X3)

                $fatal(1,
                    "Scaled score mismatch case %0d",n);

            // Compare all probabilities
            if((^P_capture) === 1'bx ||
               P_capture !== P3)

                $fatal(1,
                    "Probability mismatch case %0d",n);

            // Compare final attention outputs
            if((^O4) === 1'bx ||
               O4 !== O3 ||
               O4 !== Y_capture)

                $fatal(1,
                    "Output mismatch case %0d",n);

            // Compare overflow behavior
            if(overflow4 !== overflow3 ||
               overflow4 === 1'bx)

                $fatal(1,
                    "Overflow mismatch case %0d",n);

            @(negedge clk);

            if((n+1)%10==0 || n+1==count)

                $display(
                    "Completed %0d/%0d cases",
                    n+1,count);

        end

        $display("========================================");
        $display("F4 FULL ATTENTION BIT-EXACT VERIFICATION PASSED");
        $display("========================================");

        $display("Cases: %0d",count);

        $display("Rows: %0d",count*32);

        $display("Scores: %0d, mismatches: 0",
                 count*1024);

        $display("Scaled scores: %0d, mismatches: 0",
                 count*1024);

        $display("Probabilities: %0d, mismatches: 0",
                 count*1024);

        $display("Outputs: %0d, mismatches: 0",
                 count*256);

        $display("Overflow agreement: %0d/%0d",
                 count,count);

        $display("F3 latency: %0d cycles",lat3);

        $display("F4 latency: %0d cycles",lat4);

        $display("========================================");

        $finish;

    end

endmodule