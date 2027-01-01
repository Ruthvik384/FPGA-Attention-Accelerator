`timescale 1ns / 1ps

module tb_attention_regression_f3;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    wire [4095:0] O;

    wire [32767:0] scores;
    wire [32767:0] scaled_scores;

    wire [17407:0] P;

    wire done, busy, overflow;

    attention_top_f3 dut (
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

    // Export actual exponential LUT values

    reg [7:0] addr;
    wire [16:0] ev;

    exp_lut probe (
        .index(addr),
        .exp_value(ev)
    );

    integer fi, fo, fl;
    integer i, n, scan;
    integer cycles, count;

    initial begin

        count = 1000;

        if($value$plusargs("CASES=%d",count)) begin

            if(count<1 || count>1000)
                $fatal(1,"Invalid case count");

        end

        $display("==============================================");
        $display(" F3 ATTENTION ACCURACY REGRESSION");
        $display(" Number of test cases: %0d",count);
        $display("==============================================");

        fi = $fopen("sim_output/f3_inputs.txt","r");
        fo = $fopen("sim_output/f3_results.txt","w");
        fl = $fopen("sim_output/f3_lut.txt","w");

        if(!fi || !fo || !fl)
            $fatal(1,"File open failed");

        // Export LUT codes

        for(i=0;i<=128;i=i+1) begin

            addr = i;

            #1;

            if(^ev===1'bx)
                $fatal(1,"Unknown LUT");

            $fdisplay(fl,"%0d %0d",i,ev);

        end

        $fclose(fl);

        repeat(3) @(negedge clk);

        rst_n = 1;

        // Execute regression cases

        for(n=0;n<count;n=n+1) begin

            scan = $fscanf(fi,"%h %h %h",Q,K,V);

            if(scan!=3)
                $fatal(1,"Missing input %0d",n);

            if(busy!==0)
                $fatal(1,"Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            while(done!==1 && cycles<6500) begin

                @(negedge clk);

                cycles = cycles+1;

            end

            if(done!==1 || busy!==0 || cycles!=5842)

                $fatal(1,
                    "Handshake/latency failure case %0d",n);

            if(^{scores,scaled_scores,P,O,overflow}===1'bx)

                $fatal(1,"Unknown result case %0d",n);

            // Export all intermediate and final results

            $fdisplay(fo,"%0d %0d %0d %h %h %h %h",
                      n,
                      cycles,
                      overflow,
                      scores,
                      scaled_scores,
                      P,
                      O);

            if((n+1)%10==0 || n+1==count)

                $display("Completed %0d/%0d cases",
                         n+1,count);

            @(negedge clk);

            if(done!==0)
                $fatal(1,"Done pulse failure");

        end

        $fclose(fi);
        $fclose(fo);

        $display("==============================================");
        $display(" F3 REGRESSION SIMULATION COMPLETE");
        $display(" Total cases: %0d",count);
        $display("==============================================");

        $finish;

    end

endmodule