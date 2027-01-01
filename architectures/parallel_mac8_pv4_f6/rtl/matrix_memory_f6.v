`timescale 1ns / 1ps

module matrix_memory_f6 (

    input wire clk,

    // External byte-write interface

    input wire wr_en,
    input wire [1:0] matrix_sel,
    input wire [7:0] wr_addr,
    input wire [7:0] wr_data,

    // Independent read enables

    input wire q_en,
    input wire k_en,
    input wire v_en,

    // Q and K row addresses

    input wire [4:0] q_addr,
    input wire [4:0] k_addr,

    // V group and feature-column addresses

    input wire [2:0] v_group,
    input wire [2:0] v_col,

    // Memory read outputs

    output reg [63:0] q_data,
    output reg [63:0] k_data,

    output wire [31:0] v_data

);

    // ========================================
    // Q AND K MEMORY
    // ========================================

    (* ram_style = "block" *)
    reg [63:0] q_mem [0:31];

    (* ram_style = "block" *)
    reg [63:0] k_mem [0:31];

    // ========================================
    // Q MEMORY
    // ========================================

    integer b;

    always @(posedge clk) begin

        if (wr_en && matrix_sel == 2'd0) begin

            for (b = 0; b < 8; b = b + 1) begin

                if (wr_addr[2:0] == b)

                    q_mem[wr_addr[7:3]][8*b+:8]
                        <= wr_data;

            end

        end

        if (q_en)

            q_data <= q_mem[q_addr];

    end

    // ========================================
    // K MEMORY
    // ========================================

    integer c;

    always @(posedge clk) begin

        if (wr_en && matrix_sel == 2'd1) begin

            for (c = 0; c < 8; c = c + 1) begin

                if (wr_addr[2:0] == c)

                    k_mem[wr_addr[7:3]][8*c+:8]
                        <= wr_data;

            end

        end

        if (k_en)

            k_data <= k_mem[k_addr];

    end

    // ========================================
    // FOUR-BANK V MEMORY
    // ========================================

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1) begin: V_BANK

            (* ram_style = "block" *)
            reg [7:0] mem [0:63];

            reg [7:0] rd;

            always @(posedge clk) begin

                if (
                    wr_en &&
                    matrix_sel == 2'd2 &&
                    wr_addr[4:3] == g
                ) begin

                    mem[{
                        wr_addr[7:5],
                        wr_addr[2:0]
                    }] <= wr_data;

                end

                if (v_en)

                    rd <= mem[{v_group, v_col}];

            end

            assign v_data[8*g+:8] = rd;

        end

    endgenerate

endmodule