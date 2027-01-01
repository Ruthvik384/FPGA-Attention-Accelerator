`timescale 1ns / 1ps

module tb_attention_value_multiplier_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [543:0] P = 0;
    reg [2047:0] V = 0;

    wire [127:0] O;
    wire done, busy;

    attention_value_multiplier_f4 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .P(P),
        .V(V),

        .O(O),
        .done(done),
        .busy(busy)

    );

    integer n, j, c, cycles;

    integer seed = 731;

    integer p [0:31];
    integer v [0:255];

    integer expected, actual;

    reg signed [63:0] raw;

    initial begin

        repeat(3) @(negedge clk);

        rst_n = 1;

        $display("====================================");
        $display("F4 ROW PV4 MULTIPLIER VERIFICATION");
        $display("====================================");

        for(n=0; n<1000; n=n+1) begin

            // Generate probabilities
            for(j=0; j<32; j=j+1) begin

                case(n)

                    // Uniform probabilities
                    0: p[j] = 2048;

                    // One-hot probability
                    1: p[j] =
                        (j==17) ? 65536 : 0;

                    // Maximum-code stress tests
                    2,3: p[j] = 65536;

                    // Rounding tie test
                    4: p[j] =
                        (j==0) ? 32768 : 0;

                    // Zero probabilities
                    5: p[j] = 0;

                    default:

                        p[j] =
                            ($random(seed)
                             & 32'h7fffffff)
                            % 65537;

                endcase

                P[17*j+:17] = p[j];

                // Generate value vectors
                for(c=0; c<8; c=c+1) begin

                    case(n)

                        2: v[8*j+c] = -128;

                        3: v[8*j+c] = 127;

                        4: v[8*j+c] =
                            (c%2==0) ? 1 : -1;

                        default:

                            v[8*j+c] =
                                ($random(seed)&255)
                                -128;

                    endcase

                    V[8*(8*j+c)+:8] =
                        v[8*j+c];

                end

            end

            start = 1;

            @(negedge clk);

            start = 0;
            cycles = 0;

            // Confirm that inputs were captured
            P = 0;
            V = 0;

            while(done !== 1 && cycles < 150) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if(done !== 1 || cycles != 68)

                $fatal(1,
                    "Invalid latency: %0d",
                    cycles);

            // Verify all 8 output channels
            for(c=0; c<8; c=c+1) begin

                raw = 0;

                for(j=0; j<32; j=j+1)

                    raw = raw +
                          p[j]*v[8*j+c];

                expected =
                    (raw + 64'sd32768) >>> 16;

                actual =
                    $signed(O[16*c+:16]);

                if(actual !== expected)

                    $fatal(1,
                        "Row %0d channel %0d actual %0d expected %0d",
                        n,c,actual,expected);

            end

            @(negedge clk);

            if((n+1)%100 == 0)

                $display("Completed %0d/1000 rows",
                         n+1);

        end

        $display("====================================");
        $display("F4 ROW PV4 VERIFICATION PASSED");
        $display("====================================");

        $display("Test rows: 1000");
        $display("Outputs verified: 8000");
        $display("Mismatches: 0");

        $display("PV4 row latency: %0d cycles",
                 cycles);

        $display("====================================");

        $finish;

    end

endmodule