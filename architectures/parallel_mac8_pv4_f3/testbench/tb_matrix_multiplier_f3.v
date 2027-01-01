`timescale 1ns / 1ps

module tb_matrix_multiplier_f3;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;

    wire [32767:0] scores;
    wire done;
    wire busy;

    matrix_multiplier_f3 dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .Q(Q),
        .K(K),
        .scores(scores),
        .done(done),
        .busy(busy)
    );

    integer n, r, c, d, i;
    integer seed;
    integer expected;
    integer actual;
    integer cycles;

    integer q [0:255];
    integer k [0:255];

    initial begin

        $display("==============================================");
        $display(" F3 MAC8 MATRIX MULTIPLIER VERIFICATION");
        $display("==============================================");

        repeat(3) @(negedge clk);

        rst_n = 1;
        seed = 821;

        for(n=0;n<100;n=n+1) begin

            // Generate 32 x 8 input matrices

            for(i=0;i<256;i=i+1) begin

                q[i] = ($random(seed)&255)-128;
                k[i] = ($random(seed)&255)-128;

                case(n)

                    // Repeated identity rows

                    0: begin

                        q[i] = ((i/8)%8 == i%8);
                        k[i] = q[i];

                    end

                    // Maximum positive dot product

                    1: begin

                        q[i] = -128;
                        k[i] = -128;

                    end

                    // Extreme negative dot product

                    2: begin

                        q[i] = -128;
                        k[i] = 127;

                    end

                    // Maximum positive input

                    3: begin

                        q[i] = 127;
                        k[i] = 127;

                    end

                    default: ;

                endcase

                Q[8*i+:8] = q[i];
                K[8*i+:8] = k[i];

            end

            // Start matrix multiplication

            if(busy)
                $fatal(1,"Unexpected busy");

            start = 1;

            @(negedge clk);

            start = 0;
            cycles = 0;

            while(done !== 1'b1 && cycles < 1100) begin

                @(negedge clk);
                cycles = cycles + 1;

            end

            // Verify latency

            if(done !== 1'b1 || cycles != 1029)

                $fatal(1,"Invalid latency: %0d",cycles);

            // Verify all 1024 score values

            for(r=0;r<32;r=r+1) begin

                for(c=0;c<32;c=c+1) begin

                    expected = 0;

                    for(d=0;d<8;d=d+1)

                        expected = expected +
                            q[8*r+d]*k[8*c+d];

                    if((^scores[32*(32*r+c)+:32]) === 1'bx)

                        $fatal(1,"Unknown score");

                    actual = $signed(
                        scores[32*(32*r+c)+:32]
                    );

                    if(actual != expected)

                        $fatal(1,
                        "Case %0d row %0d col %0d: actual %0d expected %0d",
                        n,r,c,actual,expected);

                    // Display only first 8 x 8 block

                    if(n==0 && r<8 && c<8)
                        $write("%5d ",actual);

                end

                if(n==0 && r<8)
                    $display("");

            end

            @(negedge clk);

            if(done !== 0 || busy !== 0)
                $fatal(1,"Handshake error");

            if((n+1)%10 == 0)
                $display("Completed %0d/100 cases",n+1);

        end

        $display("==============================================");
        $display(" VERIFICATION PASSED");
        $display("==============================================");
        $display("Matrix test cases : 100");
        $display("Scores verified   : 102400");
        $display("Maximum error     : 0");
        $display("Matrix latency    : %0d cycles",cycles);
        $display("==============================================");

        $finish;

    end

endmodule