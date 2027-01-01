module tb_softmax_unit;

reg clk = 0;
    always #5 clk = ~clk;

reg rst_n = 0;
    reg valid_in = 0;

    reg signed [31:0] x0, x1, x2, x3;

wire [16:0] p0, p1, p2, p3;
    wire valid_out;

integer errors = 0;
    integer sum;

softmax_unit dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(valid_in),
        .x0(x0), .x1(x1), .x2(x2), .x3(x3),
        .p0(p0), .p1(p1), .p2(p2), .p3(p3),
        .valid_out(valid_out)
    );

task run_test;
        input signed [31:0] a, b, c, d;
        input [16:0] expected0, expected1;
        input [16:0] expected2, expected3;
        begin
            @(negedge clk);
            x0 = a;
            x1 = b;
            x2 = c;
            x3 = d;
            valid_in = 1;

@(negedge clk);
            valid_in = 0;

wait (valid_out == 1'b1);
            #1;

            sum = p0 + p1 + p2 + p3;

$display("P = %0d %0d %0d %0d | Sum = %0d",
                     p0, p1, p2, p3, sum);

if (p0 !== expected0 ||
                p1 !== expected1 ||
                p2 !== expected2 ||
                p3 !== expected3) begin
                $display("ERROR: Probability mismatch");
                errors = errors + 1;
            end

            if (sum <65532 || sum > 65536) begin
                $display("ERROR: Invalid probability sum");
                errors = errors + 1;
            end

@(negedge clk);
        end
    endtask

initial begin
        x0 = 0; x1 = 0; x2 = 0; x3 = 0;

repeat (5) @(negedge clk);
        rst_n = 1;

run_test(
            0, 0, 0, 0,
            16384, 16384, 16384, 16384
        );

run_test(
            65536, 131072, 196608, 262144,
            2101, 5710, 15524, 42199
        );

run_test(
            -65536, 0, 65536, 131072,
            2101, 5710, 15524, 42199
        );

run_test(
            -524288, -262144, 0, 262144,
            21, 21, 1177, 64315
        );

if (errors == 0)
            $display("TEST PASSED: Sequential Softmax");
        else
            $display("TEST FAILED: %0d errors", errors);

$finish;
    end

initial begin
        #100000;
        $fatal(1, "TEST FAILED: Timeout");
    end

endmodule