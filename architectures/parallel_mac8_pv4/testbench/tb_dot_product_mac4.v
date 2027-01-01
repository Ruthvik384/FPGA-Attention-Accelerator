`timescale 1ns / 1ps


module tb_dot_product_mac4;

localparam DATA_WIDTH = 8;
localparam ACC_WIDTH  = 32;
localparam VECTOR_LEN = 8;

reg clk;
reg rst_n;
reg start;

reg signed [63:0] q_vector;
reg signed [63:0] k_vector;

wire signed [31:0] result;
wire result_valid;
wire busy;

integer passed;
integer failed;
integer i;
integer t;
integer expected;

reg signed [7:0] q_element;
reg signed [7:0] k_element;

// DUT
dot_product #(
.DATA_WIDTH(DATA_WIDTH),
.ACC_WIDTH(ACC_WIDTH),
.VECTOR_LEN(VECTOR_LEN)
) dut (
.clk(clk),
.rst_n(rst_n),
.start(start),
.q_vector(q_vector),
.k_vector(k_vector),
.result(result),
.result_valid(result_valid),
.busy(busy)
);

// 100 MHz clock
initial clk = 0;
always #5 clk = ~clk;

// ==========================================
// TEST TASK
// ==========================================

task run_test;

input [63:0] q_data;
input [63:0] k_data;
input signed [31:0] expected_result;

integer cycles;

begin

@(negedge clk);

q_vector = q_data;
k_vector = k_data;
start = 1;

// Start accepted at next rising edge
@(posedge clk);
#1;

@(negedge clk);
start = 0;

cycles = 0;

while ((result_valid !== 1'b1)
&& (cycles < 100)) begin

@(posedge clk);
                #1;

                cycles = cycles + 1;

            end

            if (result_valid !== 1'b1) begin

$display("FAIL: Timeout");
                failed = failed + 1;

end
            else if (result === expected_result) begin

$display(
                    "PASS: Expected=%0d Result=%0d Cycles=%0d",
                    expected_result,
                    result,
                    cycles
                );

                passed = passed + 1;

end
            else begin

$display(
                    "FAIL: Expected=%0d Result=%0d Cycles=%0d",
                    expected_result,
                    result,
                    cycles
                );

                failed = failed + 1;

            end

        end

    endtask

// ==========================================
    // TEST SEQUENCE
    // ==========================================

    initial begin

rst_n = 0;
        start = 0;

q_vector = 0;
        k_vector = 0;

passed = 0;
        failed = 0;

        repeat (5) @(negedge clk);

        rst_n = 1;

$display("======================================");
        $display(" FOUR PARALLEL MAC DOT PRODUCT TEST");
        $display("======================================");

// Test 1: Positive numbers
        run_test(
            64'h0807060504030201,
            64'h0103020102030102,
            67
        );

// Test 2: All ones
        run_test(
            64'h0101010101010101,
            64'h0101010101010101,
            8
        );

// Test 3: Zero vector
        run_test(
            64'h0000000000000000,
            64'h0807060504030201,
            0
        );

// Test 4: Negative numbers
        run_test(
            64'hFFFFFFFFFFFFFFFF,
            64'h0101010101010101,
            -8
        );

// Test 5: Maximum positive INT8
        run_test(
            64'h7F7F7F7F7F7F7F7F,
            64'h7F7F7F7F7F7F7F7F,
            129032
        );

// Test 6: Minimum signed INT8
        run_test(
            64'h8080808080808080,
            64'h8080808080808080,
            131072
        );

// Test 7: Opposite extreme values
        run_test(
            64'h7F7F7F7F7F7F7F7F,
            64'h8080808080808080,
            -130048
        );

// Test 8: Alternating signs
        run_test(
            64'h01FF01FF01FF01FF,
            64'h0101010101010101,
            0
        );

// ======================================
        // 100 RANDOM SIGNED TESTS
        // ======================================

        for (t = 0; t < 100; t = t + 1) begin

q_vector = 0;
            k_vector = 0;

            expected = 0;

            for (i = 0; i < VECTOR_LEN; i = i + 1) begin

q_element = $random;
                k_element = $random;

q_vector[i*8 +: 8] = q_element;
                k_vector[i*8 +: 8] = k_element;

expected = expected +
                           q_element * k_element;

            end

            run_test(q_vector, k_vector, expected);

        end

$display("======================================");
        $display("Total tests : %0d", passed + failed);
        $display("Passed      : %0d", passed);
        $display("Failed      : %0d", failed);
        $display("======================================");

if (failed == 0)
            $display("ALL TESTS PASSED");
        else
            $fatal(1, "VERIFICATION FAILED");

        $finish;

    end

// Global watchdog
    initial begin

#1000000;
        $fatal(1, "Simulation timeout");

    end

endmodule