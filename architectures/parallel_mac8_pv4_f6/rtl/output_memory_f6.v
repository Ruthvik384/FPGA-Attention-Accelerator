`timescale 1ns / 1ps

module output_memory_f6 (
    input wire clk,
    input wire rst_n,

    input wire row_we,
    input wire wr_bank,
    input wire [4:0] wr_row,
    input wire [127:0] wr_data,

    input wire rd_bank,
    input wire [7:0] rd_addr,
    input wire rd_high,
    input wire result_valid,

    output wire [7:0] rd_data
);

    reg [2:0] rd_lane;
    reg high_reg;
    reg valid_reg;

    wire [15:0] read_words [0:7];
    wire [15:0] selected_word;

    assign selected_word = read_words[rd_lane];

    // Eight independent memory banks.
    // Each bank contains two buffers of 32 words.

    genvar g;

    generate
        for (g = 0; g < 8; g = g + 1) begin : BANK

            (* ram_style = "block" *)
            reg [15:0] mem [0:63];

            reg [15:0] read_word;

            always @(posedge clk) begin

                if (row_we)
                    mem[{wr_bank, wr_row}]
                        <= wr_data[16*g +: 16];

                if (result_valid && rd_addr[2:0] == g)
                    read_word <=
                        mem[{rd_bank, rd_addr[7:3]}];

            end

            assign read_words[g] = read_word;

        end
    endgenerate

    // Register read address metadata.

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_lane   <= 0;
            high_reg  <= 0;
            valid_reg <= 0;
        end else begin
            rd_lane   <= rd_addr[2:0];
            high_reg  <= rd_high;
            valid_reg <= result_valid;
        end
    end

    // Select the requested byte.

    assign rd_data = valid_reg ?
                     (high_reg ?
                      selected_word[15:8] :
                      selected_word[7:0])
                     : 8'd0;

endmodule