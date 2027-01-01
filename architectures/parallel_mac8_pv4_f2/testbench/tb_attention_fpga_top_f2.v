`timescale 1ns / 1ps

module tb_attention_fpga_top_f2;

    // =========================================
    // CLOCK AND RESET
    // =========================================

    reg clk = 0;

    reg rst_n = 0;

    reg start = 0;

    reg wr_en = 0;

    always #5 clk = ~clk;

    // =========================================
    // FPGA INTERFACE SIGNALS
    // =========================================

    reg [1:0] matrix_sel = 0;

    reg [6:0] wr_addr = 0;

    reg [6:0] rd_addr = 0;

    reg [7:0] wr_data = 0;

    reg rd_high = 0;

    wire [7:0] rd_data;

    wire busy;
    wire done;
    wire overflow;

    // =========================================
    // FPGA WRAPPER DUT
    // =========================================

    attention_fpga_top_f2 dut (

        .clk(clk),
        .rst_n(rst_n),

        .start(start),

        .wr_en(wr_en),

        .matrix_sel(matrix_sel),

        .wr_addr(wr_addr),

        .wr_data(wr_data),

        .rd_addr(rd_addr),

        .rd_high(rd_high),

        .rd_data(rd_data),

        .busy(busy),

        .done(done),

        .overflow(overflow)

    );

    // =========================================
    // REFERENCE ATTENTION CORE
    // =========================================

    reg [1023:0] Q = 0;
    reg [1023:0] K = 0;
    reg [1023:0] V = 0;

    wire [2047:0] expected;

    wire expected_overflow;

    attention_top_f2 ref_core (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .Q(Q),
        .K(K),
        .V(V),

        .O(expected),

        .done(),

        .busy(),

        .overflow(expected_overflow),

        .scores(),

        .scaled_scores(),

        .P()

    );

    // =========================================
    // MATRIX BYTE WRITE TASK
    // =========================================

    task write_byte;

        input [1:0] sel;

        input [6:0] addr;

        input [7:0] data;

        begin

            matrix_sel = sel;

            wr_addr = addr;

            wr_data = data;

            wr_en = 1;

            @(negedge clk);

            wr_en = 0;

        end

    endtask

    // =========================================
    // TEST VARIABLES
    // =========================================

    integer n;
    integer i;
    integer cycles;

    reg [7:0] low_byte;
    reg [7:0] high_byte;

    reg [2047:0] old_result;

    // =========================================
    // MAIN TEST PROCEDURE
    // =========================================

    initial begin

        $display(
            "=========================================="
        );

        $display(
            " F2 FPGA WRAPPER VERIFICATION"
        );

        $display(
            "=========================================="
        );

        repeat (3) @(negedge clk);

        rst_n = 1;

        old_result = 0;

        // =====================================
        // THREE COMPLETE TRANSACTIONS
        // =====================================

        for (n = 0; n < 3; n = n + 1)
        begin

            // =============================
            // LOAD Q, K AND V
            // =============================

            for (i = 0; i < 128; i = i + 1)
            begin

                // Equal attention scores.

                if (n == 0) begin

                    Q[8*i +: 8] = 0;

                    K[8*i +: 8] = 0;

                end

                // Repeated one-hot rows.

                else if (n == 1) begin

                    Q[8*i +: 8] =
                        ((i/8)%8 == i%8);

                    K[8*i +: 8] =
                        Q[8*i +: 8];

                end

                // Extreme input test.

                else begin

                    Q[8*i +: 8] = 8'h80;

                    K[8*i +: 8] =

                        (i/8 < 8) ?

                        8'h80 : 8'h7f;

                end

                V[8*i +: 8] = i - 64;

                // Load all matrices through
                // the byte-addressed interface.

                write_byte(

                    0,

                    i,

                    Q[8*i +: 8]

                );

                write_byte(

                    1,

                    i,

                    K[8*i +: 8]

                );

                write_byte(

                    2,

                    i,

                    V[8*i +: 8]

                );

            end

            // =============================
            // START ACCELERATOR
            // =============================

            rd_addr = 0;

            rd_high = 0;

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Attempt a write while busy.
            // The wrapper must ignore it.

            matrix_sel = 2;

            wr_addr = 0;

            wr_data = 8'h7f;

            wr_en = 1;

            // =============================
            // WAIT FOR COMPLETION
            // =============================

            while (
                done !== 1 &&
                cycles < 2000
            )
            begin

                @(negedge clk);

                cycles = cycles + 1;

                wr_en = 0;

                // Previous result must remain
                // stable while computation runs.

                if (
                    busy &&
                    rd_data !== old_result[7:0]
                )

                    $fatal(

                        1,

                        "Previous result not stable"

                    );

            end

            // =============================
            // VERIFY WRAPPER LATENCY
            // =============================

            if (
                done !== 1 ||
                busy !== 0 ||
                cycles != 1619
            )

                $fatal(

                    1,

                    "Wrapper latency %0d",

                    cycles

                );

            if (overflow !== expected_overflow)

                $fatal(

                    1,

                    "Overflow mismatch"

                );

            // =============================
            // READ ALL 128 INT16 OUTPUTS
            // =============================

            for (i = 0; i < 128; i = i + 1)
            begin

                // Read lower byte.

                rd_addr = i;

                rd_high = 0;

                @(negedge clk);

                low_byte = rd_data;

                // Read upper byte.

                rd_high = 1;

                @(negedge clk);

                high_byte = rd_data;

                // Compare reconstructed output.

                if (

                    {high_byte, low_byte}

                    !==

                    expected[16*i +: 16]

                )

                    $fatal(

                        1,

                        "Readback mismatch case %0d index %0d",

                        n,
                        i

                    );

                // Independent uniform reference.

                if (

                    n == 0 &&

                    $signed({high_byte, low_byte})

                    != i%8-4

                )

                    $fatal(

                        1,

                        "Uniform reference mismatch"

                    );

                if (done !== 0)

                    $fatal(

                        1,

                        "Done pulse incorrect"

                    );

            end

            old_result = expected;

            $display(

                "Case %0d PASS: %0d cycles, overflow=%0d",

                n,
                cycles,
                overflow

            );

        end

        $display(
            "=========================================="
        );

        $display(
            " FPGA WRAPPER VERIFICATION PASSED"
        );

        $display(
            " Total INT16 outputs verified: 384"
        );

        $display(
            "=========================================="
        );

        $finish;

    end

endmodule