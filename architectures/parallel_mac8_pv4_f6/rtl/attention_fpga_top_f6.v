`timescale 1ns / 1ps

module attention_fpga_top_f6 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire wr_en,
    input wire [1:0] matrix_sel,
    input wire [7:0] wr_addr,
    input wire [7:0] wr_data,

    input wire [7:0] rd_addr,
    input wire rd_high,

    output wire [7:0] rd_data,
    output wire busy,
    output reg done,
    output reg overflow
);

    reg active;
    reg committed_bank;
    reg result_valid;

    wire core_done;
    wire core_overflow;

    wire row_valid;
    wire [4:0] row_index;
    wire [127:0] row_output;

    wire core_start;

    assign core_start = start && !active;
    assign busy = active;

    // F6 attention accelerator core.

    attention_top_f6 u_attention (

        .clk(clk),
        .rst_n(rst_n),
        .start(core_start),

        .wr_en(wr_en && !active),
        .matrix_sel(matrix_sel),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .done(core_done),
        .busy(),
        .overflow(core_overflow),

        .score_valid(),
        .scaled_valid(),
        .prob_valid(),

        .score_row_index(),
        .scaled_row_index(),
        .prob_row_index(),

        .row_valid(row_valid),
        .row_index(row_index),

        .row_scores(),
        .row_scaled_scores(),
        .row_probs(),
        .row_output(row_output)
    );

    // Double-buffered output memory.

    output_memory_f6 u_output_memory (

        .clk(clk),
        .rst_n(rst_n),

        .row_we(rst_n && active && row_valid),
        .wr_bank(~committed_bank),
        .wr_row(row_index),
        .wr_data(row_output),

        .rd_bank(committed_bank),
        .rd_addr(rd_addr),
        .rd_high(rd_high),
        .result_valid(result_valid),

        .rd_data(rd_data)
    );

    // Wrapper control logic.

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            active         <= 0;
            committed_bank <= 0;
            result_valid   <= 0;
            done           <= 0;
            overflow       <= 0;

        end else begin

            done <= 0;

            if (!active) begin

                if (start)
                    active <= 1;

            end else if (core_done) begin

                // Atomically publish the completed result.

                committed_bank <= ~committed_bank;
                result_valid   <= 1;
                overflow       <= core_overflow;

                active <= 0;
                done   <= 1;

            end
        end
    end

endmodule