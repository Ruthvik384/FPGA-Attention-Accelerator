`timescale 1ns / 1ps

module tb_matrix_multiplier_f4;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [63:0] Q_row = 0;
    reg [2047:0] K = 0;

    wire [1023:0] scores;
    wire done, busy;

    matrix_multiplier_f4 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q_row(Q_row),
        .K(K),

        .scores(scores),
        .done(done),
        .busy(busy)

    );

    integer n, j, d, cycles;
    integer seed = 731;

    integer q [0:7];
    integer k [0:255];

    integer expected, actual;

    initial begin

        repeat(3) @(negedge clk);

        rst_n = 1;

        $display("======================================");
        $display("F4 ROW MAC8 MATRIX VERIFICATION");
        $display("======================================");

        for(n=0; n<1000; n=n+1) begin

            // Generate query vector
            for(d=0; d<8; d=d+1) begin

                case(n)

                    0: q[d] = 0;

                    1,2: q[d] = -128;

                    3: q[d] = 127;

                    4: q[d] = (d==0) ? 1 : 0;

                    default:
                        q[d] = ($random(seed)&255)-128;

                endcase

                Q_row[8*d+:8] = q[d];

            end

            // Generate 32 key vectors
            for(j=0; j<32; j=j+1) begin

                for(d=0; d<8; d=d+1) begin

                    case(n)

                        1: k[8*j+d] = -128;

                        2,3: k[8*j+d] = 127;

                        4: k[8*j+d] =
                            (d==j%8) ? 1 : 0;

                        default:
                            k[8*j+d] =
                                ($random(seed)&255)-128;

                    endcase

                    K[8*(8*j+d)+:8] = k[8*j+d];

                end

            end

            // Start transaction
            start = 1;

            @(negedge clk);

            start = 0;
            cycles = 0;

            // Confirm that inputs were captured
            Q_row = 0;
            K = 0;

            // Wait for completion
            while(done !== 1 && cycles < 100) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            // Check latency
            if(done !== 1 || cycles != 37)

                $fatal(1,
                    "Invalid latency: %0d",
                    cycles);

            // Verify all 32 dot products
            for(j=0; j<32; j=j+1) begin

                expected = 0;

                for(d=0; d<8; d=d+1)

                    expected =
                        expected + q[d]*k[8*j+d];

                actual =
                    $signed(scores[32*j+:32]);

                if(actual !== expected)

                    $fatal(1,
                        "Row %0d key %0d actual %0d expected %0d",
                        n,j,actual,expected);

            end

            @(negedge clk);

            if((n+1)%100 == 0)

                $display("Completed %0d/1000 rows",
                         n+1);

        end

        $display("======================================");
        $display("F4 ROW MAC8 VERIFICATION PASSED");
        $display("======================================");

        $display("Test rows: 1000");
        $display("Scores verified: 32000");
        $display("Mismatches: 0");
        $display("Matrix row latency: %0d cycles",
                 cycles);

        $display("======================================");

        $finish;

    end

endmodule