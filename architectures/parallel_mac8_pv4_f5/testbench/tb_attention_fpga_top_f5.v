`timescale 1ns / 1ps

module tb_attention_fpga_top_f5;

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

    wire busy, done, overflow;

    attention_fpga_top_f5 dut (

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

    // Reference using the verified F5 core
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

    // Write one input byte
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

    integer n, i, cycles;

    reg [7:0] low_byte;
    reg [7:0] high_byte;

    reg [4095:0] old_result;

    initial begin

        repeat(3) @(negedge clk);

        rst_n = 1;

        old_result = 0;

        $display("====================================");
        $display("F5 FPGA WRAPPER VERIFICATION");
        $display("====================================");

        for(n=0; n<3; n=n+1) begin

            // Generate and load input matrices
            for(i=0; i<256; i=i+1) begin

                if(n==0) begin

                    // Uniform attention
                    Q[8*i+:8] = 0;
                    K[8*i+:8] = 0;

                end else if(n==1) begin

                    // Repeated identity vectors
                    Q[8*i+:8] =
                        ((i/8)%8 == i%8);

                    K[8*i+:8] =
                        Q[8*i+:8];

                end else begin

                    // Overflow and saturation stress
                    Q[8*i+:8] = 8'h80;

                    K[8*i+:8] =
                        (i/8 < 16) ?
                         8'h80 : 8'h7f;

                end

                V[8*i+:8] = i-128;

                write_byte(0,i,Q[8*i+:8]);
                write_byte(1,i,K[8*i+:8]);
                write_byte(2,i,V[8*i+:8]);

            end

            rd_addr = 0;
            rd_high = 0;

            start = 1;

            @(negedge clk);

            start = 0;

            cycles = 0;

            // Attempt an illegal write while busy
            matrix_sel = 2;
            wr_addr = 0;
            wr_data = 8'h7f;
            wr_en = 1;

            while(done !== 1 && cycles < 7000)
            begin

                @(negedge clk);

                cycles = cycles + 1;

                wr_en = 0;

                // Previous completed output must remain stable
                if(busy &&
                   rd_data !== old_result[7:0])

                    $fatal(1,
                        "Previous result not stable");

            end

            // Verify wrapper latency
            if(done !== 1 ||
               busy !== 0 ||
               cycles != 2371)

                $fatal(1,
                    "Wrapper latency %0d",cycles);

            // Verify overflow behavior
            if(overflow !== expected_overflow)

                $fatal(1,"Overflow mismatch");

            // Verify all 256 INT16 outputs
            for(i=0; i<256; i=i+1) begin

                rd_addr = i;

                // Read low byte
                rd_high = 0;

                @(negedge clk);

                low_byte = rd_data;

                // Read high byte
                rd_high = 1;

                @(negedge clk);

                high_byte = rd_data;

                if({high_byte,low_byte}
                   !== expected[16*i+:16])

                    $fatal(1,
                        "Readback mismatch case %0d index %0d",
                        n,i);

                // Independent uniform attention check
                if(n==0 &&
                   $signed({high_byte,low_byte})
                   != i%8-4)

                    $fatal(1,
                        "Uniform reference mismatch");

                if(done !== 0)

                    $fatal(1,
                        "Done pulse incorrect");

            end

            old_result = expected;

            $display(
                "Case %0d PASS: %0d cycles, overflow=%0d",
                n,cycles,overflow);

        end

        $display("====================================");
        $display("FPGA WRAPPER VERIFICATION PASSED");
        $display("Total INT16 outputs verified: 768");
        $display("====================================");

        $finish;

    end

endmodule
