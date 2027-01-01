`timescale 1ns / 1ps

module tb_f3_datapath;

    reg clk = 0;
    reg rst_n = 0;

    reg start_s = 0;
    reg start_v = 0;

    always #5 clk = ~clk;

    // Scaling signals

    reg [32767:0] scores = 0;

    wire [32767:0] scaled_scores;

    wire overflow;
    wire done_s, busy_s;

    scaling_unit_f3 sc (
        .clk(clk),
        .rst_n(rst_n),
        .start(start_s),
        .scores(scores),
        .scaled_scores(scaled_scores),
        .overflow(overflow),
        .done(done_s),
        .busy(busy_s)
    );

    // PV4 signals

    reg [17407:0] P = 0;
    reg [2047:0] V = 0;

    wire [4095:0] O;
    wire done_v, busy_v;

    attention_value_multiplier_f3 pv (
        .clk(clk),
        .rst_n(rst_n),
        .start(start_v),
        .P(P),
        .V(V),
        .O(O),
        .done(done_v),
        .busy(busy_v)
    );

    integer n, i, j, r, c;
    integer seed, s;
    integer expected, actual;
    integer cycles_s, cycles_v;

    integer p [0:1023];
    integer v [0:255];

    integer expected_overflow;
    integer count;

    reg signed [63:0] raw;

    initial begin

        $display("==============================================");
        $display(" F3 SCALING AND PV4 VERIFICATION");
        $display("==============================================");

        repeat(3) @(negedge clk);

        rst_n = 1;
        seed = 731;

        if(!$value$plusargs("CASES=%d",count))
            count = 100;

        for(n=0;n<count;n=n+1) begin

            expected_overflow = 0;

            // Generate input values

            for(i=0;i<1024;i=i+1) begin

                s = ($random(seed)%131073);

                if(n==0)
                    s = i-32;

                if(n==1)
                    s = 131072;

                if(n==2)
                    s = -130048;

                scores[32*i+:32] = s;

                p[i] = $random(seed)&65535;

                if(i<256)
                    v[i] = ($random(seed)&255)-128;

                // Uniform distribution

                if(n==0) begin

                    p[i] = 2048;

                    if(i<256)
                        v[i] = (i%256)-128;

                end

                // Maximum negative accumulation

                if(n==1) begin

                    p[i] = 65536;

                    if(i<256)
                        v[i] = -128;

                end

                // Maximum positive accumulation

                if(n==2) begin

                    p[i] = 65536;

                    if(i<256)
                        v[i] = 127;

                end

                P[17*i+:17] = p[i];

                if(i<256)
                    V[8*i+:8] = v[i];

            end

            // ==========================================

            // SCALING UNIT VERIFICATION

            // ==========================================

            start_s = 1;

            @(negedge clk);

            start_s = 0;
            cycles_s = 0;

            while(done_s !== 1 && cycles_s < 1100) begin

                @(negedge clk);

                cycles_s = cycles_s + 1;

            end

            if(done_s !== 1 || cycles_s != 1028)

                $fatal(1,
                    "Scaling latency: %0d",cycles_s);

            for(i=0;i<1024;i=i+1) begin

                raw = $signed(scores[32*i+:32]);
                raw = raw * 23170;

                if(raw > 64'sd2147483647) begin

                    expected = 32'h7fffffff;
                    expected_overflow = 1;

                end else if(raw < -64'sd2147483648) begin

                    expected = 32'h80000000;
                    expected_overflow = 1;

                end else begin

                    expected = raw;

                end

                if((^scaled_scores[32*i+:32]) === 1'bx)

                    $fatal(1,"Unknown scaled score");

                actual =
                    $signed(scaled_scores[32*i+:32]);

                if(actual != expected)

                    $fatal(1,
                        "Scale mismatch case %0d index %0d",
                        n,i);

            end

            if(overflow !== expected_overflow[0])

                $fatal(1,"Overflow flag mismatch");

            // ==========================================

            // PV4 VERIFICATION

            // ==========================================

            start_v = 1;

            @(negedge clk);

            start_v = 0;
            cycles_v = 0;

            while(done_v !== 1 && cycles_v < 2100) begin

                @(negedge clk);

                cycles_v = cycles_v + 1;

            end

            if(done_v !== 1 || cycles_v != 2052)

                $fatal(1,
                    "PV latency: %0d",cycles_v);

            for(r=0;r<32;r=r+1) begin

                for(c=0;c<8;c=c+1) begin

                    raw = 0;

                    // Independent 32-term reference

                    for(j=0;j<32;j=j+1)

                        raw = raw +
                            p[32*r+j]*v[8*j+c];

                    // Reference rounding

                    expected = (raw+32768) >>> 16;

                    if((^O[16*(8*r+c)+:16]) === 1'bx)

                        $fatal(1,"Unknown output");

                    actual =
                        $signed(O[16*(8*r+c)+:16]);

                    if(actual != expected)

                        $fatal(1,
                            "PV mismatch case %0d row %0d column %0d actual %0d expected %0d",
                            n,r,c,actual,expected);

                end

            end

            @(negedge clk);

            if((n+1)%10 == 0 || n+1 == count)

                $display("Completed %0d/%0d cases",
                         n+1,count);

        end

        $display("==============================================");
        $display(" VERIFICATION PASSED");
        $display("==============================================");

        $display("Scaling: %0d values, 0 mismatches, %0d cycles",
                 count*1024,cycles_s);

        $display("PV4: %0d values, 0 mismatches, %0d cycles",
                 count*256,cycles_v);

        $display("Overflow flags: %0d/%0d passed",
                 count,count);

        $display("==============================================");

        $finish;

    end

endmodule