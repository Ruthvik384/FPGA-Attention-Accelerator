
`timescale 1ns/1ps

module tb_attention_top;

    reg clk;
    reg rst_n;
    reg start;

    reg [255:0] Q;
    reg [255:0] K;
    reg [255:0] V;

    wire [511:0] O;
    wire done;
    wire busy;

    integer r, c;
    integer file_out;
    integer cycle_count;

    reg signed [15:0] output_element;

    // ==========================================
    // CLOCK GENERATION
    // ==========================================
    // 100 MHz clock, 10 ns period

    always #5 clk = ~clk;

    // ==========================================
    // DUT INSTANTIATION
    // ==========================================

    attention_top dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .Q(Q),
        .K(K),
        .V(V),
        .O(O),
        .done(done),
        .busy(busy)
    );

    // ==========================================
    // CYCLE COUNTER
    // ==========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            cycle_count <= 0;
        else if (busy)
            cycle_count <= cycle_count + 1;
    end

    // ==========================================
    // MAIN TEST
    // ==========================================

    initial begin

        clk = 0;
        rst_n = 0;
        start = 0;

        Q = 0;
        K = 0;
        V = 0;

        cycle_count = 0;

        // Waveform file
        $dumpfile("sim_output/attention_top.vcd");
        $dumpvars(0, tb_attention_top);

        $display("");
        $display("============================================");
        $display(" FULL ATTENTION ACCELERATOR VERIFICATION");
        $display("============================================");

        // ======================================
        // INITIALIZE Q, K, V MATRICES
        // ======================================

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1) begin

                case (r)

                    0: begin
                        Q[(r*8+c)*8 +: 8] =
                            (c % 2 == 0);

                        K[(r*8+c)*8 +: 8] =
                            (c % 2 == 0);
                    end

                    1: begin
                        Q[(r*8+c)*8 +: 8] =
                            (c % 2 == 1);

                        K[(r*8+c)*8 +: 8] =
                            (c % 2 == 1);
                    end

                    2: begin
                        Q[(r*8+c)*8 +: 8] =
                            ((c % 4 == 0) ||
                             (c % 4 == 1));

                        K[(r*8+c)*8 +: 8] =
                            ((c % 4 == 0) ||
                             (c % 4 == 1));
                    end

                    3: begin
                        Q[(r*8+c)*8 +: 8] =
                            ((c % 4 == 2) ||
                             (c % 4 == 3));

                        K[(r*8+c)*8 +: 8] =
                            ((c % 4 == 2) ||
                             (c % 4 == 3));
                    end

                endcase

                // Value matrix
                V[(r*8+c)*8 +: 8] =
                    4 + 4*r + 4*c;

            end
        end

        // ======================================
        // DISPLAY INPUT MATRICES
        // ======================================

        $display("\nQ MATRIX:");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1)
                $write("%0d ",
                    $signed(Q[(r*8+c)*8 +: 8]));
            $write("\n");
        end

        $display("\nK MATRIX:");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1)
                $write("%0d ",
                    $signed(K[(r*8+c)*8 +: 8]));
            $write("\n");
        end

        $display("\nV MATRIX:");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 8; c = c + 1)
                $write("%0d ",
                    $signed(V[(r*8+c)*8 +: 8]));
            $write("\n");
        end

        // ======================================
        // RESET
        // ======================================

        repeat (3) @(negedge clk);
        rst_n = 1;

        // ======================================
        // START ACCELERATOR
        // ======================================

        @(negedge clk);
        start = 1;

        @(negedge clk);
        start = 0;

        $display("\nAccelerator started...");

        // Wait for completion
        wait(done === 1'b1);
        #1;

        $display("\nAccelerator completed!");
        $display("Clock cycles: %0d", cycle_count);

        // ======================================
        // DEBUG 1: QK TRANSPOSE SCORE MATRIX
        // ======================================

        $display("");
        $display("============================================");
        $display(" DEBUG 1: QK^T SCORE MATRIX (INT32)");
        $display("============================================");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                $write("%0d ",
                    $signed(
                        dut.score_matrix[
                            (r*4+c)*32 +: 32
                        ]
                    )
                );

            end
            $write("\n");
        end

        // ======================================
        // DEBUG 2: SCALED SCORE MATRIX
        // ======================================

        $display("");
        $display("============================================");
        $display(" DEBUG 2: SCALED SCORES (Q16.16)");
        $display("============================================");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                $write("%0d ",
                    $signed(
                        dut.scaled_matrix[
                            (r*4+c)*32 +: 32
                        ]
                    )
                );

            end
            $write("\n");
        end

        // ======================================
        // DEBUG 3: SOFTMAX PROBABILITIES
        // ======================================

        $display("");
        $display("============================================");
        $display(" DEBUG 3: SOFTMAX PROBABILITIES (Q0.16)");
        $display("============================================");

        for (r = 0; r < 4; r = r + 1) begin
            for (c = 0; c < 4; c = c + 1) begin

                $write("%0d ",
                    dut.probability_matrix[
                        (r*4+c)*17 +: 17
                    ]
                );

            end
            $write("\n");
        end

        // ======================================
        // DEBUG 4: FINAL OUTPUT MATRIX
        // ======================================

        $display("");
        $display("============================================");
        $display(" DEBUG 4: FINAL ATTENTION OUTPUT (INT16)");
        $display("============================================");

        file_out = $fopen(
            "sim_output/rtl_attention_output.txt", "w"
        );

        if (file_out == 0)
            $fatal(1, "Could not open RTL output file");

        for (r = 0; r < 4; r = r + 1) begin

            for (c = 0; c < 8; c = c + 1) begin

                output_element = $signed(
                    O[(r*8+c)*16 +: 16]
                );

                $write("%0d ", output_element);
                $fwrite(file_out, "%0d ", output_element);

            end

            $write("\n");
            $fwrite(file_out, "\n");

        end

        $fclose(file_out);

        // ======================================
        // FINISH
        // ======================================

        $display("");
        $display("============================================");
        $display(" RTL SIMULATION COMPLETED");
        $display("============================================");

        $display("Results saved to:");
        $display("sim_output/rtl_attention_output.txt");

        $display("");
        $display("Next: Compare against Python reference.");

        $finish;

    end

    // ==========================================
    // TIMEOUT PROTECTION
    // ==========================================

    initial begin
        #20000;
        $fatal(1, "TEST FAILED: Simulation timeout");
    end

endmodule
