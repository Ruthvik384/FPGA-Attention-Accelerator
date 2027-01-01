`timescale 1ns / 1ps

module tb_attention_regression;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst_n = 0;
    reg start = 0;

    reg [255:0] Q;
    reg [255:0] K;
    reg [255:0] V;

    wire [511:0] O;

    wire done;
    wire busy;

    // =====================================================
    // DUT INSTANTIATION
    // =====================================================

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

    // =====================================================
    // EXPONENTIAL LUT PROBE
    // =====================================================

    reg [7:0] lut_index;

    wire [16:0] lut_value;

    exp_lut lut_probe (
        .index(lut_index),
        .exp_value(lut_value)
    );

    // =====================================================
    // VARIABLES
    // =====================================================

    integer fi;
    integer fo;
    integer fp;
    integer fl;

    integer case_id;
    integer row_id;

    integer cycles;
    integer scan;
    integer i;

    localparam NUM_CASES = 1000;

    // =====================================================
    // CAPTURE SOFTMAX PROBABILITIES
    // =====================================================

    always @(posedge clk)
    begin

        if (rst_n && dut.u_softmax.valid_out)
        begin

            if (row_id >= 4)

                $fatal(
                    1,
                    "Extra Softmax row in case %0d",
                    case_id
                );

            if ((^{
                dut.u_softmax.p0,
                dut.u_softmax.p1,
                dut.u_softmax.p2,
                dut.u_softmax.p3
            }) === 1'bx)

                $fatal(
                    1,
                    "Unknown probability in case %0d",
                    case_id
                );

            $fdisplay(
                fp,
                "%0d %0d %0d %0d %0d %0d",
                case_id,
                row_id,
                dut.u_softmax.p0,
                dut.u_softmax.p1,
                dut.u_softmax.p2,
                dut.u_softmax.p3
            );

            row_id = row_id + 1;

        end

    end

    // =====================================================
    // MAIN TEST PROCESS
    // =====================================================

    initial
    begin

        Q = 0;
        K = 0;
        V = 0;

        lut_index = 0;

        case_id = 0;
        row_id = 0;

        $display("========================================");
        $display("  E2 ATTENTION ACCURACY VERIFICATION");
        $display("  Number of test cases: %0d", NUM_CASES);
        $display("========================================");

        // Open input and output files

        fi = $fopen(
            "sim_output/e2_inputs.txt", "r"
        );

        fo = $fopen(
            "sim_output/e2_outputs.txt", "w"
        );

        fp = $fopen(
            "sim_output/e2_probs.txt", "w"
        );

        fl = $fopen(
            "sim_output/e2_lut.txt", "w"
        );

        if (!fi || !fo || !fp || !fl)

            $fatal(1, "File opening failed");

        // =================================================
        // EXPORT ACTUAL EXPONENTIAL LUT
        // =================================================

        for (i = 0; i <= 128; i = i + 1)
        begin

            lut_index = i;

            #1;

            if ((^lut_value) === 1'bx)

                $fatal(1, "Unknown LUT entry");

            $fdisplay(
                fl,
                "%0d %0d",
                i,
                lut_value
            );

        end

        $fclose(fl);

        // =================================================
        // RESET
        // =================================================

        repeat (3) @(negedge clk);

        rst_n = 1;

        @(negedge clk);

        // =================================================
        // RUN ALL TEST CASES
        // =================================================

        for (
            case_id = 0;
            case_id < NUM_CASES;
            case_id = case_id + 1
        )
        begin

            scan = $fscanf(
                fi,
                "%h %h %h",
                Q,
                K,
                V
            );

            if (scan != 3)

                $fatal(
                    1,
                    "Missing input at case %0d",
                    case_id
                );

            row_id = 0;

            if (busy)

                $fatal(1, "Unexpected busy signal");

            // Start accelerator

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Wait for completion

            while (
                done !== 1'b1 &&
                cycles < 2000
            )
            begin

                @(negedge clk);

                cycles = cycles + 1;

            end

            if (done !== 1'b1)

                $fatal(
                    1,
                    "Timeout in case %0d",
                    case_id
                );

            if ((^O) === 1'bx)

                $fatal(1, "Unknown output detected");

            if (row_id != 4)

                $fatal(
                    1,
                    "Expected 4 probability rows, got %0d",
                    row_id
                );

            // Save output

            $fdisplay(
                fo,
                "%0d %0d %0128h",
                case_id,
                cycles,
                O
            );

            if ((case_id + 1) % 100 == 0)

                $display(
                    "Completed %0d/%0d cases",
                    case_id + 1,
                    NUM_CASES
                );

            @(negedge clk);

            while (busy)

                @(negedge clk);

        end

        // =================================================
        // FINISH
        // =================================================

        $fclose(fi);
        $fclose(fo);
        $fclose(fp);

        $display("========================================");
        $display("  REGRESSION SIMULATION COMPLETE");
        $display("  Total cases: %0d", NUM_CASES);
        $display("========================================");

        $finish;

    end

    // =====================================================
    // SIMULATION WATCHDOG
    // =====================================================

    initial
    begin

        #25000000;

        $fatal(1, "Global simulation timeout");

    end

endmodule