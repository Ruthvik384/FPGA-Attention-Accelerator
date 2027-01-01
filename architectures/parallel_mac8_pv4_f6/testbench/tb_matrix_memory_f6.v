`timescale 1ns / 1ps

module tb_matrix_memory_f6;

    reg clk = 0;

    always #5 clk = ~clk;

    reg wr_en = 0;

    reg [1:0] matrix_sel = 0;

    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;

    reg q_en = 0;
    reg k_en = 0;
    reg v_en = 0;

    reg [4:0] q_addr = 0;
    reg [4:0] k_addr = 0;

    reg [2:0] v_group = 0;
    reg [2:0] v_col = 0;

    wire [63:0] q_data;
    wire [63:0] k_data;

    wire [31:0] v_data;

    // ========================================
    // DEVICE UNDER TEST
    // ========================================

    matrix_memory_f6 dut (

        .clk(clk),

        .wr_en(wr_en),
        .matrix_sel(matrix_sel),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .q_en(q_en),
        .k_en(k_en),
        .v_en(v_en),

        .q_addr(q_addr),
        .k_addr(k_addr),

        .v_group(v_group),
        .v_col(v_col),

        .q_data(q_data),
        .k_data(k_data),
        .v_data(v_data)

    );

    // ========================================
    // DETERMINISTIC TEST PATTERN
    // ========================================

    function [7:0] pattern;

        input integer m;
        input integer a;

        begin

            pattern = (a*37 + m*71 + 13) & 255;

        end

    endfunction

    integer m, a, r, d, l, n;

    reg [63:0] q_expected;
    reg [63:0] k_expected;

    reg [31:0] v_expected;

    initial begin

        @(negedge clk);

        $display("========================================");
        $display("F6 BANKED MATRIX MEMORY VERIFICATION");
        $display("========================================");

        // Two independent loading and readback tests

        for (n = 0; n < 2; n = n + 1) begin

            // =================================
            // WRITE ALL INPUT MATRICES
            // =================================

            for (m = 0; m < 3; m = m + 1) begin

                for (a = 0; a < 256; a = a + 1) begin

                    wr_en = 1;

                    matrix_sel = m;

                    wr_addr = a;

                    wr_data = pattern(m + 3*n, a);

                    @(negedge clk);

                end

            end

            wr_en = 0;

            // =================================
            // ENABLE SIMULTANEOUS READS
            // =================================

            q_en = 1;
            k_en = 1;
            v_en = 1;

            for (r = 0; r < 64; r = r + 1) begin

                q_addr = r % 32;

                k_addr = 31 - r % 32;

                v_group = r / 8;

                v_col = r % 8;

                // Expected Q and K rows

                for (d = 0; d < 8; d = d + 1) begin

                    q_expected[8*d+:8] =
                        pattern(
                            3*n,
                            8*(r%32) + d
                        );

                    k_expected[8*d+:8] =
                        pattern(
                            1 + 3*n,
                            8*(31-r%32) + d
                        );

                end

                // Expected four parallel V elements

                for (l = 0; l < 4; l = l + 1) begin

                    v_expected[8*l+:8] =
                        pattern(
                            2 + 3*n,
                            8*(4*(r/8)+l) + r%8
                        );

                end

                @(negedge clk);

                // Verify synchronous read outputs

                if (q_data !== q_expected)
                    $fatal(
                        1,
                        "Q mismatch pass=%0d row=%0d",
                        n, r
                    );

                if (k_data !== k_expected)
                    $fatal(
                        1,
                        "K mismatch pass=%0d row=%0d",
                        n, r
                    );

                if (v_data !== v_expected)
                    $fatal(
                        1,
                        "V mismatch pass=%0d group/col=%0d",
                        n, r
                    );

            end

            q_en = 0;
            k_en = 0;
            v_en = 0;

            $display(
                "Pass %0d: banked concurrent reads verified",
                n
            );

        end

        $display("========================================");
        $display("F6 MATRIX MEMORY VERIFICATION PASSED");
        $display("========================================");

        $display("Input bytes written: 1536");

        $display("Concurrent read cycles checked: 128");

        $display("Read bytes verified: 2560");

        $display("========================================");

        $finish;

    end

endmodule