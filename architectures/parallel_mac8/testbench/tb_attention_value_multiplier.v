module tb_attention_value_multiplier;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg [271:0] P;
    reg [255:0] V;

    wire [511:0] O;
    wire done;
    wire busy;

    integer i, j;
    integer errors = 0;
    integer expected;
    reg signed [15:0] actual;

    always #5 clk = ~clk;

    attention_value_multiplier dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .P(P),
        .V(V),
        .O(O),
        .done(done),
        .busy(busy)
    );

    initial begin
        P = 0;
        V = 0;

        // P = 0.25 for all 16 elements
        for (i = 0; i < 16; i = i + 1)
            P[i*17 +: 17] = 17'd16384;

        // V[k][j] = 4 + 4*k + 4*j
        for (i = 0; i < 4; i = i + 1)
            for (j = 0; j < 8; j = j + 1)
                V[(i*8+j)*8 +: 8] =
                    4 + 4*i + 4*j;

        repeat (2) @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait(done == 1);
        #1;

        $display("Attention Output Matrix:");

        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                actual = $signed(
                    O[(i*8+j)*16 +: 16]
                );

                expected = 10 + 4*j;

                $write("%0d ", actual);

                if (actual !== expected)
                    errors = errors + 1;
            end
            $write("\n");
        end

        if (errors == 0)
            $display("TEST PASSED: Attention x V");
        else
            $display(
                "TEST FAILED: %0d mismatches", errors
            );

        $finish;
    end

    initial begin
        #5000;
        $fatal(1, "TEST FAILED: Timeout");
    end

endmodule
