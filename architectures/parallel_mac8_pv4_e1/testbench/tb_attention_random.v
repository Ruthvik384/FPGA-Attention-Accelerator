
`timescale 1ns/1ps

module tb_attention_random;

    reg clk = 0;
    reg rst_n = 0;
    reg start = 0;

    reg [255:0] Q;
    reg [255:0] K;
    reg [255:0] V;

    wire [511:0] O;
    wire done;
    wire busy;

    reg [7:0] q_mem [0:31];
    reg [7:0] k_mem [0:31];
    reg [7:0] v_mem [0:31];

    integer test_id;
    integer i;
    integer output_file;
    integer cycles;
    integer completed;

    reg [1023:0] q_filename;
    reg [1023:0] k_filename;
    reg [1023:0] v_filename;
    reg [1023:0] out_filename;

    always #5 clk = ~clk;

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

    initial begin
        Q = 0;
        K = 0;
        V = 0;
        completed = 0;

        $display("========================================");
        $display(" RANDOMIZED ATTENTION VERIFICATION");
        $display("========================================");

        for (test_id = 0; test_id < 10;
             test_id = test_id + 1) begin

            // Reset accelerator for each test
            rst_n = 0;
            start = 0;

            repeat (3) @(negedge clk);

            $sformat(q_filename,
                "sim_output/random_tests/q_%0d.mem",
                test_id);

            $sformat(k_filename,
                "sim_output/random_tests/k_%0d.mem",
                test_id);

            $sformat(v_filename,
                "sim_output/random_tests/v_%0d.mem",
                test_id);

            $readmemh(q_filename, q_mem);
            $readmemh(k_filename, k_mem);
            $readmemh(v_filename, v_mem);

            for (i = 0; i < 32; i = i + 1) begin
                Q[i*8 +: 8] = q_mem[i];
                K[i*8 +: 8] = k_mem[i];
                V[i*8 +: 8] = v_mem[i];
            end

            @(negedge clk);
            rst_n = 1;

            @(negedge clk);
            start = 1;

            @(negedge clk);
            start = 0;

            // Wait for accelerator completion
            cycles = 0;

            while (done !== 1'b1 && cycles < 2000) begin
                @(negedge clk);
                cycles = cycles + 1;
            end

            if (done !== 1'b1) begin
                $display("TIMEOUT on test %0d", test_id);
                $fatal(1, "Accelerator did not finish");
            end

            #1;

            $sformat(out_filename,
                "sim_output/random_tests/output_%0d.txt",
                test_id);

            output_file = $fopen(out_filename, "w");

            if (output_file == 0)
                $fatal(1, "Cannot open output file");

            for (i = 0; i < 32; i = i + 1) begin
                $fdisplay(output_file, "%0d",
                    $signed(O[i*16 +: 16]));
            end

            $fclose(output_file);

            completed = completed + 1;

            $display(
                "Test %0d completed in %0d cycles",
                test_id, cycles
            );

        end

        $display("");
        $display("RTL SIMULATION COMPLETE");
        $display("%0d / 10 tests completed", completed);

        $finish;
    end

endmodule
