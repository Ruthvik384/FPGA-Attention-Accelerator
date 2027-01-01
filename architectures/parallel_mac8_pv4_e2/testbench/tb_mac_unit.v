

module tb_mac_unit;

    reg clk;
    reg rst_n;
    reg enable;
    reg clear_acc;

    reg signed [7:0] a;
    reg signed [7:0] b;

    wire signed [31:0] acc_out;

    // DUT
    mac_unit dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .clear_acc(clear_acc),
        .a(a),
        .b(b),
        .acc_out(acc_out)
    );

    // Clock generation
    always #5 clk = ~clk;

    initial begin

        clk = 0;
        rst_n = 0;
        enable = 0;
        clear_acc = 0;
        a = 0;
        b = 0;

        // Reset
        #10;
        rst_n = 1;

        // First multiplication: 3 * -2 = -6
        @(negedge clk);
        enable = 1;
        a = 3;
        b = -2;

        // Second multiplication: 4 * 5 = 20
        @(negedge clk);
        a = 4;
        b = 5;

        // Expected accumulator = -6 + 20 = 14
        @(negedge clk);
        enable = 0;

        #1;
        $display("MAC Result = %d", acc_out);

        if (acc_out == 14)
            $display("TEST PASSED");
        else
            $display("TEST FAILED");

        // Clear accumulator
        @(negedge clk);
        clear_acc = 1;

        @(negedge clk);
        clear_acc = 0;

        #1;
        $display("Accumulator after clear = %d", acc_out);

        $finish;

    end

endmodule