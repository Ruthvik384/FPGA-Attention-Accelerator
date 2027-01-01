`timescale 1ns / 1ps

module tb_attention_fpga_top_f6;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;
    reg wr_en = 0;

    always #5 clk = ~clk;

    reg [1:0] matrix_sel = 0;
    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;

    reg [7:0] rd_addr = 0;
    reg rd_high = 0;

    wire [7:0] rd_data;
    wire busy;
    wire done;
    wire overflow;

    // Device under test.

    attention_fpga_top_f6 dut (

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

    // Verified F5 reference accelerator.

    reg [2047:0] Q = 0;
    reg [2047:0] K = 0;
    reg [2047:0] V = 0;

    wire [4095:0] expected;
    wire expected_overflow;

    attention_top_f5 ref_core (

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

        .row_index(),
        .row_valid(),
        .row_scores(),
        .row_scaled_scores(),
        .row_probs(),
        .row_output()
    );

    // Write one byte into the F6 matrix memory.

    task write_byte;

        input [1:0] sel;
        input [7:0] addr;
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

    integer n;
    integer i;
    integer cycles;

    reg [7:0] low_byte;
    reg [7:0] high_byte;

    reg [4095:0] old_result;

    initial begin

        $display("========================================");
        $display(" F6 FPGA WRAPPER VERIFICATION");
        $display("========================================");

        repeat (3) @(negedge clk);

        rst_n = 1;
        old_result = 0;

        // Three directed test cases.

        for (n = 0; n < 3; n = n + 1) begin

            // Load all Q, K and V matrix elements.

            for (i = 0; i < 256; i = i + 1) begin

                if (n == 0) begin

                    // Uniform attention.

                    Q[8*i +: 8] = 0;
                    K[8*i +: 8] = 0;

                end else if (n == 1) begin

                    // Identity-like attention.

                    Q[8*i +: 8] =
                        ((i/8)%8 == i%8);

                    K[8*i +: 8] =
                        Q[8*i +: 8];

                end else begin

                    // Overflow stress case.

                    Q[8*i +: 8] = 8'h80;

                    K[8*i +: 8] =
                        (i/8 < 16) ?
                        8'h80 : 8'h7f;

                end

                // Different V matrices for each case.

                V[8*i +: 8] =
                    (n == 0) ? i-128 :
                    ((n == 1) ? 127-i :
                     ((i*13)%256)-128);

                write_byte(0, i, Q[8*i +: 8]);
                write_byte(1, i, K[8*i +: 8]);
                write_byte(2, i, V[8*i +: 8]);

            end

            rd_addr = 0;
            rd_high = 0;

            // Start both accelerators.

            start = 1;

            @(negedge clk);

            start = 0;
            cycles = 0;

            // Attempt an illegal write while busy.

            matrix_sel = 2;
            wr_addr = 0;
            wr_data = 8'h7f;
            wr_en = 1;

            while (done !== 1 && cycles < 7000) begin

                @(negedge clk);

                cycles = cycles + 1;
                wr_en = 0;

                // Previous completed output must remain
                // readable during the next computation.

                if (rd_data !==
                    old_result[
                        16*rd_addr + 8*rd_high +: 8
                    ])
                    $fatal(
                        1,
                        "Previous result not stable"
                    );

                rd_addr = cycles[7:0];
                rd_high = cycles[8];

            end

            // Verify completion and latency.

            if (done !== 1 ||
                busy !== 0 ||
                cycles != 2403)

                $fatal(
                    1,
                    "Wrapper latency error: %0d",
                    cycles
                );

            if (overflow !== expected_overflow)

                $fatal(
                    1,
                    "Overflow mismatch"
                );

            // Read 256 INT16 outputs, one byte per clock.

            for (i = 0; i < 256; i = i + 1) begin

                rd_addr = i;
                rd_high = 0;

                @(negedge clk);

                low_byte = rd_data;

                rd_high = 1;

                @(negedge clk);

                high_byte = rd_data;

                // Compare against F5.

                if ({high_byte, low_byte} !==
                    expected[16*i +: 16])

                    $fatal(
                        1,
                        "Readback mismatch case %0d index %0d",
                        n,
                        i
                    );

                // Independent uniform-attention check.

                if (n == 0 &&
                    $signed({high_byte,low_byte})
                        != i%8-4)

                    $fatal(
                        1,
                        "Uniform reference mismatch"
                    );

                // Done must be a single-clock pulse.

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

        // Verify reset invalidates previous output
        // without physically clearing memory arrays.

        rst_n = 0;

        @(negedge clk);

        rst_n = 1;

        for (i = 0; i < 256; i = i + 1) begin

            rd_addr = i;
            rd_high = 0;

            @(negedge clk);

            if (rd_data !== 0)

                $fatal(
                    1,
                    "Reset read low byte failed"
                );

            rd_high = 1;

            @(negedge clk);

            if (rd_data !== 0)

                $fatal(
                    1,
                    "Reset read high byte failed"
                );

        end

        $display("========================================");
        $display(" FPGA WRAPPER VERIFICATION PASSED");
        $display("========================================");
        $display("Total INT16 outputs verified: 768");
        $display("Wrapper latency: 2403 cycles");
        $display("Previous result retention: PASS");
        $display("Busy write protection: PASS");
        $display("Reset verification: PASS");
        $display("========================================");

        $finish;

    end

endmodule