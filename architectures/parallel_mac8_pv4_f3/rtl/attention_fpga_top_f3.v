`timescale 1ns / 1ps

module attention_fpga_top_f3 (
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

    // Three 32 x 8 INT8 matrices

    reg [2047:0] Q_reg;
    reg [2047:0] K_reg;
    reg [2047:0] V_reg;

    // 256 INT16 attention output values

    reg [4095:0] result_reg;

    reg active;

    wire [4095:0] O_internal;

    wire core_done;
    wire core_overflow;

    assign busy = active;

    wire core_start = start && !active;

    // ==============================================
    // F3 attention accelerator core
    // ==============================================

    attention_top_f3 u_attention (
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

    // ==============================================
    // FPGA input and output interface
    // ==============================================

    always @(posedge clk or negedge rst_n) begin

        if(!rst_n) begin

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

            // Registered byte readback

            rd_data <=
                result_reg[16*rd_addr+
                           8*rd_high+:8];

            if(!active) begin

                // Start has priority over writes

                if(start) begin

                    active <= 1;

                end else if(wr_en) begin

                    case(matrix_sel)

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

            end else if(core_done) begin

                // Store the completed output atomically

                result_reg <= O_internal;

                overflow <= core_overflow;

                active <= 0;
                done <= 1;

            end

        end

    end

endmodule