`timescale 1ns/1ps

module tb_softmax_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg valid_in = 0;

    always #5 clk = ~clk;

    reg [1023:0] scores = 0;
    wire [543:0] probs;
    wire valid_out, busy;

    softmax_unit_f4 dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(valid_in),
        .scores(scores),
        .probs(probs),
        .valid_out(valid_out),
        .busy(busy)
    );

    // Independent exact-division reference

    reg [7:0] addr;
    wire [16:0] ev;

    exp_lut probe (
        .index(addr),
        .exp_value(ev)
    );

    reg [16:0] lut [0:128];

    integer x [0:31];

    integer n, j, c, seed;
    integer expected, got, error;
    integer max_error = 0;

    reg signed [63:0] maximum;
    reg signed [63:0] distance;
    reg signed [63:0] idx;
    reg signed [63:0] total;

    reg [63:0] e [0:31];

    initial begin

        $display("==============================================");
        $display(" F4 THIRTY-TWO-TOKEN SOFTMAX VERIFICATION");
        $display("==============================================");

        // Read exponential LUT

        for(j=0;j<=128;j=j+1) begin
            addr = j;
            #1;
            lut[j] = ev;
        end

        repeat(3) @(negedge clk);

        rst_n = 1;
        seed = 7621;

        // 1000 independent test rows

        for(n=0;n<1000;n=n+1) begin

            for(j=0;j<32;j=j+1)
                x[j] = ($random(seed)%1000000);

            case(n)

                // Uniform distribution

                0: begin
                    for(j=0;j<32;j=j+1)
                        x[j] = 0;
                end

                // Extreme signed score differences

                1: begin
                    for(j=0;j<32;j=j+1)
                        x[j] = 32'h80000000;

                    x[31] = 32'h7fffffff;
                end

                // LUT boundary tests

                2: begin
                    x[0] = 0;
                    x[1] = -2047;
                    x[2] = -2048;
                    x[3] = -2049;
                    x[4] = -522239;
                    x[5] = -522240;
                    x[6] = -524288;
                    x[7] = -65536;
                end

                default: begin
                    if(n%4 == 0)
                        for(j=0;j<32;j=j+1)
                            x[j] = ($random(seed)%32768);
                end

            endcase

            // Reference maximum

            maximum = x[0];

            for(j=1;j<32;j=j+1)
                if(x[j] > maximum)
                    maximum = x[j];

            // Reference exponential summation

            total = 0;

            for(j=0;j<32;j=j+1) begin

                scores[32*j+:32] = x[j];

                distance = maximum - x[j];

                idx = (distance + 2048) >> 12;

                if(idx > 128)
                    idx = 128;

                e[j] = lut[idx];
                total = total + e[j];

            end

            // Start DUT

            if(busy)
                $fatal(1,"Unexpected busy");

            valid_in = 1;

            @(negedge clk);

            valid_in = 0;
            c = 0;

            while(valid_out !== 1'b1 && c < 100) begin
                @(negedge clk);
                c = c + 1;
            end

            // Verify latency

            if(valid_out !== 1'b1 || c != 52)
                $fatal(1,"Invalid latency: %0d",c);

            // Check all 32 probabilities

            for(j=0;j<32;j=j+1) begin

                expected = (e[j]*65536)/total;

                if((^probs[17*j+:17]) === 1'bx)
                    $fatal(1,"Unknown output");

                got = probs[17*j+:17];

                error = got - expected;

                if(error < 0)
                    error = -error;

                if(error > max_error)
                    max_error = error;

                if(error > 1)
                    $fatal(1,
                        "Row %0d lane %0d: got %0d expected %0d",
                        n,j,got,expected);

                if(n == 0)
                    $display("Uniform probability[%0d] = %0d",
                              j,got);

            end

            @(negedge clk);

            if(valid_out !== 0)
                $fatal(1,"Valid pulse incorrect");

        end

        $display("==============================================");
        $display(" VERIFICATION PASSED");
        $display("==============================================");
        $display("Total test rows       : 1000");
        $display("Total probabilities   : 32000");
        $display("Maximum error (LSB)   : %0d",max_error);
        $display("Softmax latency       : %0d cycles",c);
        $display("==============================================");

        $finish;

    end

endmodule
