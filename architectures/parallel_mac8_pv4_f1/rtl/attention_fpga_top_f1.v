`timescale 1ns / 1ps

module attention_fpga_top_f1 (

    input wire clk,
    input wire rst_n,
    input wire start,

    // MATRIX WRITE INTERFACE

    input wire wr_en,

    input wire [1:0] matrix_sel,

    input wire [5:0] wr_addr,

    input wire [7:0] wr_data,

    // OUTPUT READ INTERFACE

    input wire [5:0] rd_addr,

    input wire rd_high,

    output reg [7:0] rd_data,

    // STATUS SIGNALS

    output wire busy,

    output reg done,

    output reg overflow

);

    // ========================================
    // INPUT AND OUTPUT REGISTERS
    // ========================================

    reg [511:0] Q_reg;
    reg [511:0] K_reg;
    reg [511:0] V_reg;

    reg [1023:0] result_reg;

    reg active;

    // ========================================
    // INTERNAL ACCELERATOR SIGNALS
    // ========================================

    wire [1023:0] O_internal;

    wire core_done;
    wire core_overflow;

    wire core_start = start && !active;

    assign busy = active;

    // ========================================
    // F1 ATTENTION ACCELERATOR
    // ========================================

    attention_top_f1 u_attention (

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

        .scores(),
        .scaled_scores(),
        .P()

    );

    // ========================================
    // FPGA INTERFACE CONTROL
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

            // Read one byte from the most recently
            // completed attention output.

            rd_data <= result_reg[
                16*rd_addr + 8*rd_high +: 8
            ];

            if (!active) begin

                // START has priority over writes.

                if (start) begin

                    active <= 1;

                end else if (wr_en) begin

                    // Select input matrix.

                    case (matrix_sel)

                        2'd0: begin

                            Q_reg[8*wr_addr+:8]
                                <= wr_data;

                        end

                        2'd1: begin

                            K_reg[8*wr_addr+:8]
                                <= wr_data;

                        end

                        2'd2: begin

                            V_reg[8*wr_addr+:8]
                                <= wr_data;

                        end

                        default: ;

                    endcase

                end

            end else if (core_done) begin

                // Capture complete output matrix.

                result_reg <= O_internal;

                overflow <= core_overflow;

                active <= 0;

                done <= 1;

            end

        end

    end

endmodule