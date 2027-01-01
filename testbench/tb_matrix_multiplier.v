module tb_matrix_multiplier;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg [255:0] Q;
    reg [255:0] K;

    wire [511:0] S;
    wire done;
    wire busy;

    integer i, j;
    integer errors = 0;

    always #5 clk = ~clk;

    matrix_multiplier dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .Q(Q),
        .K(K),
        .S(S),
        .done(done),
        .busy(busy)
    );

    initial begin
        Q = 0;
        K = 0;

        // Initialize four rows
        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                Q[(i*8+j)*8 +: 8] = j + 1;

                if (j % 2 == 0)
                    K[(i*8+j)*8 +: 8] = 2;
                else
                    K[(i*8+j)*8 +: 8] = 1;
            end
        end

        repeat (2) @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait(done == 1);
        #1;

        $display("Calculated Score Matrix:");

        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 4; j = j + 1) begin

                $write("%0d ",
                    $signed(S[(i*4+j)*32 +: 32]));

                if ($signed(S[(i*4+j)*32 +: 32])
                    !== 32'sd52)
                    errors = errors + 1;
            end
            $write("\n");
        end

        if (errors == 0)
            $display("TEST PASSED");
        else
            $display("TEST FAILED: %0d errors", errors);

        $finish;
    end

    initial begin
        #5000;
        $display("TEST FAILED: Timeout");
        $finish;
    end

endmodule
