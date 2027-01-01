`timescale 1ns / 1ps

module attention_fpga_top_f5 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire wr_en,
    input wire [1:0] matrix_sel,
    input wire [7:0] wr_addr,
    input wire [7:0] wr_data,

    input wire [7:0] rd_addr,
    input wire rd_high,

    output reg [7:0] rd_data,

    output wire busy,
    output reg done,
    output reg overflow

);

    // ========================================
    // INPUT MATRIX STORAGE
    // ========================================

    reg [2047:0] Q_reg;
    reg [2047:0] K_reg;
    reg [2047:0] V_reg;

    // Final attention output storage

    reg [4095:0] result_reg;

    reg active;

    wire [4095:0] O_internal;

    wire core_done;
    wire core_overflow;

    assign busy = active;

    wire core_start = start && !active;

    // ========================================
    // F5 PIPELINED ATTENTION CORE
    // ========================================

    attention_top_f5 u_attention (

        .clk(clk),
        .rst_n(rst_n),
        .start(core_start),

        .Q(Q_reg),
        .K(K_reg),
        .V(V_reg),

        .O(O_internal),

        .done(core_done),
        .busy(),
        .overflow(core_overflow),

        .score_valid(),
        .scaled_valid(),
        .prob_valid(),
        .row_valid(),

        .score_row_index(),
        .scaled_row_index(),
        .prob_row_index(),
        .row_index(),

        .row_scores(),
        .row_scaled_scores(),
        .row_probs(),
        .row_output()

    );

    // ========================================
    // FPGA INTERFACE CONTROLLER
    // ========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            Q_reg <= 0;
            K_reg <= 0;
            V_reg <= 0;

            result_reg <= 0;

            active <= 0;
            done <= 0;
            overflow <= 0;

            rd_data <= 0;

        end else begin

            done <= 0;

            // Read the previously completed result.
            // rd_high selects the low or high byte.

            rd_data <=
                result_reg[16*rd_addr + 8*rd_high +: 8];

            // =================================
            // IDLE STATE
            // =================================

            if (!active) begin

                // Start has priority over writing.

                if (start) begin

                    active <= 1;

                end else if (wr_en) begin

                    case (matrix_sel)

                        2'd0:
                            Q_reg[8*wr_addr+:8]
                                <= wr_data;

                        2'd1:
                            K_reg[8*wr_addr+:8]
                                <= wr_data;

                        2'd2:
                            V_reg[8*wr_addr+:8]
                                <= wr_data;

                        default: ;

                    endcase

                end

            // =================================
            // COMPLETION
            // =================================

            end else if (core_done) begin

                result_reg <= O_internal;

                overflow <= core_overflow;

                active <= 0;
                done <= 1;

            end

        end

    end

endmodule