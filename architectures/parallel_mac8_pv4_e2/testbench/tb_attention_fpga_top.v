
`timescale 1ns / 1ps

module tb_attention_fpga_top;

    reg clk;
    reg rst_n;

    reg wr_en;
    reg [1:0] matrix_sel;
    reg [4:0] wr_addr;
    reg [7:0] data_in;

    reg start;

    reg [5:0] rd_addr;
    wire [7:0] data_out;

    wire done;
    wire busy;

    integer i;
    integer j;
    integer errors;
    integer cycles;
    integer actual;
    integer expected;

    reg [15:0] output_word;

    reg [7:0] q_mem [0:31];
    reg [7:0] k_mem [0:31];
    reg [7:0] v_mem [0:31];

    // Clock: 100 MHz
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // DUT
    attention_fpga_top dut (
        .clk(clk),
        .rst_n(rst_n),

        .wr_en(wr_en),
        .matrix_sel(matrix_sel),
        .wr_addr(wr_addr),
        .data_in(data_in),

        .start(start),

        .rd_addr(rd_addr),
        .data_out(data_out),

        .done(done),
        .busy(busy)
    );

    // Write one byte into Q, K or V
    task write_byte;
        input [1:0] sel;
        input [4:0] addr;
        input [7:0] value;
        begin
            @(negedge clk);

            matrix_sel = sel;
            wr_addr = addr;
            data_in = value;
            wr_en = 1'b1;

            @(negedge clk);
            wr_en = 1'b0;
        end
    endtask

    // Read one signed INT16 output
    // Little-endian: low byte first
    task read_word;
        input integer index;
        output reg [15:0] value;

        reg [7:0] low_byte;
        reg [7:0] high_byte;

        begin
            rd_addr = index * 2;
            #1;
            low_byte = data_out;

            rd_addr = index * 2 + 1;
            #1;
            high_byte = data_out;

            value = {high_byte, low_byte};
        end
    endtask

    initial begin

        rst_n = 1'b0;
        wr_en = 1'b0;
        matrix_sel = 2'd0;
        wr_addr = 5'd0;
        data_in = 8'd0;
        start = 1'b0;
        rd_addr = 6'd0;

        errors = 0;
        cycles = 0;

        // -----------------------------------
        // Initialize Q matrix
        // -----------------------------------

        for (i = 0; i < 32; i = i + 1) begin
            q_mem[i] = 8'd0;
            k_mem[i] = 8'd0;
            v_mem[i] = 8'd0;
        end

        // Q row 0: 1 0 1 0 1 0 1 0
        // Q row 1: 0 1 0 1 0 1 0 1
        // Q row 2: 1 1 0 0 1 1 0 0
        // Q row 3: 0 0 1 1 0 0 1 1

        for (j = 0; j < 8; j = j + 1) begin
            if ((j % 2) == 0)
                q_mem[j] = 8'd1;
            else
                q_mem[j] = 8'd0;

            if ((j % 2) == 1)
                q_mem[8+j] = 8'd1;
            else
                q_mem[8+j] = 8'd0;

            if ((j % 4) < 2)
                q_mem[16+j] = 8'd1;
            else
                q_mem[16+j] = 8'd0;

            if ((j % 4) >= 2)
                q_mem[24+j] = 8'd1;
            else
                q_mem[24+j] = 8'd0;
        end

        // K = Q
        for (i = 0; i < 32; i = i + 1) begin
            k_mem[i] = q_mem[i];
        end

        // -----------------------------------
        // Initialize V matrix
        // V[i][j] = 4*(i+j+1)
        // -----------------------------------

        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                v_mem[i*8+j] = 4*(i+j+1);
            end
        end

        // -----------------------------------
        // Reset
        // -----------------------------------

        repeat (5) @(negedge clk);
        rst_n = 1'b1;

        $display("");
        $display("====================================");
        $display("FPGA ATTENTION WRAPPER VERIFICATION");
        $display("====================================");

        // -----------------------------------
        // Load Q
        // -----------------------------------

        for (i = 0; i < 32; i = i + 1) begin
            write_byte(2'd0, i, q_mem[i]);
        end

        $display("Q matrix loaded.");

        // -----------------------------------
        // Load K
        // -----------------------------------

        for (i = 0; i < 32; i = i + 1) begin
            write_byte(2'd1, i, k_mem[i]);
        end

        $display("K matrix loaded.");

        // -----------------------------------
        // Load V
        // -----------------------------------

        for (i = 0; i < 32; i = i + 1) begin
            write_byte(2'd2, i, v_mem[i]);
        end

        $display("V matrix loaded.");

        // -----------------------------------
        // Start accelerator
        // -----------------------------------

        @(negedge clk);
        start = 1'b1;

        @(negedge clk);
        start = 1'b0;

        $display("");
        $display("Accelerator started...");

        // -----------------------------------
        // Wait for done
        // -----------------------------------

        cycles = 0;

        while ((done !== 1'b1) && (cycles < 5000)) begin
            @(negedge clk);
            cycles = cycles + 1;
        end

        if (done !== 1'b1) begin
            $display("TEST FAILED: Accelerator timeout");
            $fatal(1);
        end

        $display("Accelerator completed!");
        $display("Clock cycles: %0d", cycles);

        // -----------------------------------
        // Read and verify output
        // -----------------------------------

        $display("");
        $display("RTL ATTENTION OUTPUT MATRIX:");
        $display("------------------------------------");

        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 8; j = j + 1) begin

                read_word(i*8+j, output_word);

                actual = $signed(output_word);

                case (i)
                    0: expected = 9  + 4*j;
                    1: expected = 10 + 4*j;
                    2: expected = 10 + 4*j;
                    3: expected = 11 + 4*j;
                    default: expected = 0;
                endcase

                $write("%0d ", actual);

                if (actual !== expected) begin
                    errors = errors + 1;
                    $display("");
                    $display(
                        "MISMATCH [%0d][%0d]: RTL=%0d EXPECTED=%0d",
                        i, j, actual, expected
                    );
                end
            end

            $display("");
        end

        $display("------------------------------------");

        // -----------------------------------
        // Final verification
        // -----------------------------------

        if (errors == 0) begin
            $display("");
            $display("TEST PASSED: FPGA Attention Wrapper");
            $display("All 32 output elements matched.");
        end
        else begin
            $display("");
            $display("TEST FAILED: %0d mismatches", errors);
            $fatal(1);
        end

        $finish;
    end

endmodule
