`timescale 1ns / 1ps

module tb_attention_power;

    parameter VECTOR_FILE =
    "C:/Users/sairu/OneDrive/Desktop/Att_Acc/architectures/parallel_mac8_pv4_f6/sim_output/power_vectors.txt";

    parameter CASES = 9;
    parameter EXPECTED_CYCLES = 6401;
    parameter HALF_PERIOD = 3.846;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;
    reg wr_en = 0;

    // Approximately 130 MHz clock.

    always #(HALF_PERIOD) clk = ~clk;

    reg [1:0] matrix_sel = 0;
    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;
    reg [7:0] rd_addr = 0;
    reg rd_high = 0;

    wire [7:0] rd_data;

    wire busy;
    wire done;
    wire overflow;

    attention_fpga_top_f4 dut (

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

    reg [2047:0] Q;
    reg [2047:0] K;
    reg [2047:0] V;

    reg [4095:0] expected;

    reg [7:0] low_byte;
    reg [7:0] high_byte;

    integer fi;
    integer n;
    integer i;
    integer scan;
    integer flag;
    integer cycles;

    initial begin

        fi = $fopen(VECTOR_FILE, "r");

        if (!fi)
            $fatal(1, "Cannot open power vectors");

        // Allow FPGA global reset to settle.

        #200;

        @(negedge clk);

        rst_n = 1;

        #100;

        @(negedge clk);

        for (n = 0; n < CASES; n = n + 1) begin

            scan = $fscanf(
                fi,
                "%h %h %h %h %d",
                Q, K, V, expected, flag
            );

            if (scan != 5)
                $fatal(1, "Missing power vector %0d", n);

            if (busy !== 0)
                $fatal(1, "Unexpected busy");

            // Load Q, K and V matrices.

            for (i = 0; i < 256; i = i + 1) begin

                wr_en = 1;
                wr_addr = i;

                matrix_sel = 0;
                wr_data = Q[8*i +: 8];

                @(negedge clk);

                matrix_sel = 1;
                wr_data = K[8*i +: 8];

                @(negedge clk);

                matrix_sel = 2;
                wr_data = V[8*i +: 8];

                @(negedge clk);

            end

            wr_en = 0;

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            while (done !== 1 && cycles < 10000) begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (done !== 1 ||
                busy !== 0 ||
                cycles != EXPECTED_CYCLES)

                $fatal(
                    1,
                    "Completion/latency error case %0d cycles %0d",
                    n, cycles
                );

            if (overflow !== flag[0])
                $fatal(1, "Overflow mismatch");

            // Read and verify attention output bytes.

            for (i = 0; i < 256; i = i + 1) begin

                rd_addr = i;
                rd_high = 0;

                @(negedge clk);

                low_byte = rd_data;

                rd_high = 1;

                @(negedge clk);

                high_byte = rd_data;

                if ({high_byte, low_byte} !==
                    expected[16*i +: 16])

                    $fatal(
                        1,
                        "Readback mismatch case %0d index %0d",
                        n, i
                    );

            end

            $display(
                "Power case %0d PASS: %0d cycles",
                n, cycles
            );

        end

        $fclose(fi);

        $display(
            "POWER STIMULUS PASSED: %0d cases, %0d outputs",
            CASES, CASES*256
        );

        $stop;

    end

endmodule
