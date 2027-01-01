module tb_dot_product;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg signed [63:0] q_vector;
    reg signed [63:0] k_vector;

    wire signed [31:0] result;
    wire result_valid;
    wire busy;

    always #5 clk = ~clk;

    dot_product dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .q_vector(q_vector),
        .k_vector(k_vector),
        .result(result),
        .result_valid(result_valid),
        .busy(busy)
    );

    initial begin
        // Packed vectors: element 0 is rightmost
        q_vector = {8'd8, 8'd7, 8'd6, 8'd5,
                    8'd4, 8'd3, 8'd2, 8'd1};

        k_vector = {8'd1, 8'd2, 8'd1, 8'd2,
                    8'd1, 8'd2, 8'd1, 8'd2};

        repeat (2) @(negedge clk);
        rst_n = 1;

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        wait (result_valid == 1);

        #1;

        $display("Dot Product Result = %0d", result);

        if (result == 52)
            $display("TEST PASSED");
        else
            $display("TEST FAILED");

        $finish;
    end

    initial begin
        #1000;
        $display("TEST FAILED: Timeout");
        $finish;
    end

endmodule