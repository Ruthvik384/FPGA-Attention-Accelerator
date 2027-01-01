`timescale 1ns / 1ps

module attention_fpga_top_f2 (

    input wire clk,
    input wire rst_n,
    input wire start,

    input wire wr_en,

    input wire [1:0] matrix_sel,

    input wire [6:0] wr_addr,

    input wire [7:0] wr_data,

    input wire [6:0] rd_addr,

    input wire rd_high,

    output reg [7:0] rd_data,

    output wire busy,

    output reg done,

    output reg overflow

);

    // =========================================
    // INPUT MATRIX STORAGE
    // =========================================

    reg [1023:0] Q_reg;
    reg [1023:0] K_reg;
    reg [1023:0] V_reg;

    // =========================================
    // OUTPUT MATRIX STORAGE
    // =========================================

    reg [2047:0] result_reg;

    // =========================================
    // INTERNAL CONTROL SIGNALS
    // =========================================

    reg active;

    wire [2047:0] O_internal;

    wire core_done;
    wire core_overflow;

    assign busy = active;

    wire core_start = start && !active;

    // =========================================
    // ATTENTION ACCELERATOR CORE
    // =========================================

    attention_top_f2 u_attention (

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

    // =========================================
    // BYTE-ADDRESSED INTERFACE CONTROLLER
    // =========================================

    always @(posedge clk or negedge rst_n)
    begin

        if (!rst_n) begin

            Q_reg <= 0;
            K_reg <= 0;
            V_reg <= 0;

            result_reg <= 0;

            active <= 0;

            done <= 0;

            overflow <= 0;

            rd_data <= 0;

        end

        else begin

            done <= 0;

            // =================================
            // READ PREVIOUS RESULT
            // =================================

            rd_data <= result_reg[

                16*rd_addr + 8*rd_high +: 8

            ];

            // =================================
            // IDLE STATE
            // =================================

            if (!active) begin

                // Start has priority over write.

                if (start) begin

                    active <= 1;

                end

                // =============================
                // LOAD INPUT MATRICES
                // =============================

                else if (wr_en) begin

                    case (matrix_sel)

                        2'd0: begin

                            Q_reg[8*wr_addr +: 8]
                                <= wr_data;

                        end

                        2'd1: begin

                            K_reg[8*wr_addr +: 8]
                                <= wr_data;

                        end

                        2'd2: begin

                            V_reg[8*wr_addr +: 8]
                                <= wr_data;

                        end

                        default: begin
                        end

                    endcase

                end

            end

            // =================================
            // CAPTURE COMPLETED RESULT
            // =================================

            else if (core_done) begin

                result_reg <= O_internal;

                overflow <= core_overflow;

                active <= 0;

                done <= 1;

            end

        end

    end

endmodule