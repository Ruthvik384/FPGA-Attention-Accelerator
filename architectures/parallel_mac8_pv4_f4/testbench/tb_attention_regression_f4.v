`timescale 1ns / 1ps

module tb_attention_regression_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    wire [4095:0] O;

    wire done, busy, overflow;

    wire [4:0] row_index;
    wire row_valid;

    wire [1023:0] row_scores;
    wire [1023:0] row_scaled_scores;
    wire [543:0] row_probs;
    wire [127:0] row_output;

    attention_top_f4 dut (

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

        .row_index(row_index),
        .row_valid(row_valid),

        .row_scores(row_scores),
        .row_scaled_scores(row_scaled_scores),
        .row_probs(row_probs),
        .row_output(row_output)

    );

    // Reconstruct full matrices for verification.
    // These buffers exist only in the testbench.
    reg [32767:0] scores;
    reg [32767:0] scaled_scores;
    reg [17407:0] P;
    reg [4095:0] captured_O;

    // Capture exponential LUT values
    reg [7:0] addr;
    wire [16:0] ev;

    exp_lut probe (

        .index(addr),
        .exp_value(ev)

    );

    integer fi, fo, fl;
    integer i, n, scan;
    integer cycles, count, rows;

    initial begin

        count = 1000;

        if($value$plusargs("CASES=%d",count)) begin

            if(count < 1 || count > 1000)

                $fatal(1,"Invalid case count");

        end

        // Open regression files
        fi = $fopen(
            "sim_output/f4_inputs.txt","r");

        fo = $fopen(
            "sim_output/f4_results.txt","w");

        fl = $fopen(
            "sim_output/f4_lut.txt","w");

        if(!fi || !fo || !fl)

            $fatal(1,"File open failed");

        // Export LUT contents
        for(i=0; i<=128; i=i+1) begin

            addr = i;

            #1;

            if(^ev === 1'bx)

                $fatal(1,"Unknown LUT");

            $fdisplay(fl,"%0d %0d",i,ev);

        end

        $fclose(fl);

        repeat(3) @(negedge clk);

        rst_n = 1;

        $display("====================================");
        $display("F4 ATTENTION REGRESSION SIMULATION");
        $display("====================================");

        for(n=0; n<count; n=n+1) begin

            // Read Q, K and V input matrices
            scan = $fscanf(fi,"%h %h %h",Q,K,V);

            if(scan != 3)

                $fatal(1,
                    "Missing input %0d",n);

            if(busy !== 0)

                $fatal(1,"Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;
            rows = 0;

            // Run complete attention operation
            while(done !== 1 && cycles < 7000)
            begin

                @(negedge clk);

                cycles = cycles + 1;

                // Capture streamed intermediate rows
                if(row_valid) begin

                    if(rows >= 32 ||
                       row_index !== rows[4:0])

                        $fatal(1,
                            "Wrong row sequence case %0d",
                            n);

                    scores[1024*rows+:1024]
                        = row_scores;

                    scaled_scores[1024*rows+:1024]
                        = row_scaled_scores;

                    P[544*rows+:544]
                        = row_probs;

                    captured_O[128*rows+:128]
                        = row_output;

                    rows = rows + 1;

                end

            end

            // Verify latency and handshake
            if(done !== 1 ||
               busy !== 0 ||
               cycles != 6400 ||
               rows != 32)

                $fatal(1,
                    "Handshake/latency failure case %0d",
                    n);

            // Reject unknown values
            if(^{scores,scaled_scores,P,O,overflow}
               === 1'bx ||
               O !== captured_O)

                $fatal(1,
                    "Invalid result case %0d",
                    n);

            // Export results in F3-compatible format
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

            if((n+1)%10 == 0 ||
               n+1 == count)

                $display(
                    "Completed %0d/%0d cases",
                    n+1,count);

            @(negedge clk);

            if(done !== 0)

                $fatal(1,"Done pulse failure");

        end

        $fclose(fi);
        $fclose(fo);

        $display("====================================");
        $display("F4 REGRESSION SIMULATION COMPLETE");
        $display("====================================");

        $finish;

    end

endmodule