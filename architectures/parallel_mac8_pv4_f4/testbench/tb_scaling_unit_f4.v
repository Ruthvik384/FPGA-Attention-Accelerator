`timescale 1ns / 1ps

module tb_scaling_unit_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [1023:0] scores = 0;

    wire [1023:0] scaled_scores;
    wire overflow, done, busy;

    scaling_unit_f4 dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .scores(scores),
        .scaled_scores(scaled_scores),
        .overflow(overflow),
        .done(done),
        .busy(busy)
    );

    integer n, i;
    integer seed = 731;
    integer cycles;

    reg signed [31:0] s;
    reg signed [31:0] expected;
    reg signed [63:0] raw;

    reg expected_overflow;

    initial begin

        repeat(3) @(negedge clk);

        rst_n = 1;

        for(n=0; n<1000; n=n+1) begin

            expected_overflow = 0;

            // Generate test inputs
            for(i=0; i<32; i=i+1) begin

                case(n)

                    0: s = i-16;

                    1: s = 131072;

                    2: s = -130048;

                    3: s = (i%2==0) ?
                           32'h7fffffff :
                           32'h80000000;

                    default:
                        s = $random(seed)%131073;

                endcase

                scores[32*i+:32] = s;

            end

            start = 1;

            @(negedge clk);

            start = 0;
            cycles = 0;

            while(done !== 1 && cycles < 100) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            // Verify latency
            if(done !== 1 || cycles != 35)

                $fatal(1,
                    "Invalid latency: %0d",
                    cycles);

            // Reference calculation
            for(i=0; i<32; i=i+1) begin

                raw = $signed(scores[32*i+:32]);

                raw = raw * 64'sd23170;

                if(raw > 64'sd2147483647) begin

                    expected = 32'h7fffffff;
                    expected_overflow = 1;

                end

                else if(raw < -64'sd2147483648) begin

                    expected = 32'h80000000;
                    expected_overflow = 1;

                end

                else
                    expected = raw[31:0];

                if(scaled_scores[32*i+:32]
                   !== expected)

                    $fatal(1,
                        "Mismatch row %0d element %0d",
                        n,i);

            end

            if(overflow !== expected_overflow)

                $fatal(1,
                    "Overflow mismatch row %0d",
                    n);

            @(negedge clk);

        end

        $display("====================================");
        $display("F4 ROW SCALING VERIFICATION PASSED");
        $display("====================================");
        $display("Test rows: 1000");
        $display("Scores verified: 32000");
        $display("Mismatches: 0");
        $display("Overflow flags: 1000/1000 passed");
        $display("Row scaling latency: %0d cycles",
                  cycles);
        $display("====================================");

        $finish;

    end

endmodule