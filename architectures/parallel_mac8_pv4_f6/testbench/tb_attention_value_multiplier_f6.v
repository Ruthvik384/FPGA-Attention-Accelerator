`timescale 1ns / 1ps

module tb_attention_value_multiplier_f6;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    always #5 clk = ~clk;

    // ========================================
    // MEMORY WRITE INTERFACE
    // ========================================

    reg wr_en = 0;

    reg [7:0] wr_addr = 0;
    reg [7:0] wr_data = 0;

    // Input matrices

    reg [543:0] P;
    reg [2047:0] V;

    // Memory read interface

    wire v_en;

    wire [2:0] v_group;
    wire [2:0] v_col;

    wire [31:0] v_data;

    // Verification outputs

    wire [127:0] O;
    wire [127:0] ref_O;

    wire done;
    wire busy;

    wire ref_done;
    wire ref_busy;

    // ========================================
    // F6 BANKED MEMORY
    // ========================================

    matrix_memory_f6 mem (

        .clk(clk),

        .wr_en(wr_en),
        .matrix_sel(2'd2),

        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .q_en(1'b0),
        .k_en(1'b0),

        .q_addr(5'b0),
        .k_addr(5'b0),

        .q_data(),
        .k_data(),

        .v_en(v_en),

        .v_group(v_group),
        .v_col(v_col),

        .v_data(v_data)

    );

    // ========================================
    // F6 MEMORY-CONNECTED PV4
    // ========================================

    attention_value_multiplier_f6 dut (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .P(P),

        .v_en(v_en),

        .v_group(v_group),
        .v_col(v_col),

        .v_data(v_data),

        .O(O),

        .done(done),
        .busy(busy)

    );

    // ========================================
    // F5 REFERENCE PV4
    // ========================================

    attention_value_multiplier_f5 ref5 (

        .clk(clk),
        .rst_n(rst_n),
        .start(start),

        .P(P),
        .V(V),

        .O(ref_O),

        .done(ref_done),
        .busy(ref_busy)

    );

    integer n, r, i, j, c;

    integer cycles;

    integer lat5, lat6;

    integer reads;

    integer p_int;
    integer v_int;

    integer acc;
    integer expected;

    integer remaining;
    integer x;

    integer seed = 57321;

    initial begin

        repeat (3) @(negedge clk);

        rst_n = 1;

        $display("========================================");
        $display("F6 MEMORY-CONNECTED PV4 VERIFICATION");
        $display("========================================");

        // ====================================
        // GENERATE 32 V MATRICES
        // ====================================

        for (n = 0; n < 32; n = n + 1) begin

            for (i = 0; i < 256; i = i + 1) begin

                case (n)

                    0: V[8*i+:8] = 0;

                    1: V[8*i+:8] = -128;

                    2: V[8*i+:8] = 127;

                    3: V[8*i+:8] = i-128;

                    default:

                        V[8*i+:8] = $random(seed);

                endcase

                wr_en = 1;

                wr_addr = i;

                wr_data = V[8*i+:8];

                @(negedge clk);

            end

            wr_en = 0;

            // =================================
            // GENERATE 32 PROBABILITY ROWS
            // =================================

            for (r = 0; r < 32; r = r + 1) begin

                remaining = 65536;

                for (j = 0; j < 32; j = j + 1)
                begin

                    case (r%4)

                        // Uniform probability

                        0:

                            P[17*j+:17] = 17'd2048;

                        // One-hot probability

                        1:

                            P[17*j+:17] =

                                (j == r) ?

                                17'd65536 : 17'd0;

                        // Random normalized probability

                        2: begin

                            if (j == 31)

                                x = remaining;

                            else

                                x =

                                    ($random(seed) &
                                    32'h7fffffff)

                                    % (remaining+1);

                            P[17*j+:17] = x;

                            remaining = remaining-x;

                        end

                        // Maximum operand stress test
                        // Deliberately not normalized

                        3:

                            P[17*j+:17] = 17'd65536;

                    endcase

                end

                if (
                    busy !== 0 ||
                    ref_busy !== 0
                )
                    $fatal(1, "Unexpected busy");

                start = 1;

                @(negedge clk);

                start = 0;

                cycles = 0;

                lat5 = 0;
                lat6 = 0;

                reads = 0;

                // =============================
                // MONITOR EXECUTION
                // =============================

                while (
                    (lat5 == 0 || lat6 == 0) &&
                    cycles < 150
                ) begin

                    if (v_en) begin

                        if (
                            reads >= 64 ||

                            {v_col,v_group}
                            !== reads[5:0]
                        )
                            $fatal(
                                1,
                                "V read address mismatch"
                            );

                        reads = reads + 1;

                    end

                    @(negedge clk);

                    cycles = cycles + 1;

                    if (done)

                        lat6 = cycles;

                    if (ref_done)

                        lat5 = cycles;

                end

                // =============================
                // VERIFY LATENCY
                // =============================

                if (
                    lat5 != 68 ||
                    lat6 != 69 ||
                    reads != 64 ||
                    busy !== 0 ||
                    ref_busy !== 0
                )

                    $fatal(
                        1,
                        "Latency/read failure F5=%0d F6=%0d reads=%0d",
                        lat5, lat6, reads
                    );

                // =============================
                // BIT-EXACT F5/F6 COMPARISON
                // =============================

                if (O !== ref_O)

                    $fatal(
                        1,
                        "F5/F6 mismatch matrix=%0d row=%0d",
                        n, r
                    );

                // =============================
                // INDEPENDENT INTEGER REFERENCE
                // =============================

                for (c = 0; c < 8; c = c + 1)
                begin

                    acc = 0;

                    for (j = 0; j < 32; j = j + 1)
                    begin

                        p_int = P[17*j+:17];

                        v_int = $signed(

                            V[8*(j*8+c)+:8]

                        );

                        acc =

                            acc + p_int*v_int;

                    end

                    expected =

                        (acc+32768) >>> 16;

                    if (
                        O[16*c+:16] !== expected[15:0]
                    )

                        $fatal(
                            1,
                            "Reference mismatch matrix=%0d row=%0d col=%0d",
                            n, r, c
                        );

                end

                @(negedge clk);

                if (
                    done !== 0 ||
                    ref_done !== 0
                )

                    $fatal(1, "Done pulse failure");

            end

            if ((n+1)%8 == 0)

                $display(
                    "Completed %0d/32 matrices",
                    n+1
                );

        end

        $display("========================================");
        $display("F6 MEMORY-CONNECTED PV4 VERIFICATION PASSED");
        $display("========================================");

        $display("Matrices: 32");

        $display("Probability rows: 1024");

        $display("Outputs checked: 8192");

        $display("Mismatches: 0");

        $display(
            "F5 row latency: %0d cycles",
            lat5
        );

        $display(
            "F6 row latency: %0d cycles",
            lat6
        );

        $display("========================================");

        $finish;

    end

endmodule