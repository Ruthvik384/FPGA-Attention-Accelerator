
`timescale 1ns / 1ps

module attention_fpga_top (
    input  wire       clk,
    input  wire       rst_n,

    input  wire       wr_en,
    input  wire [1:0] matrix_sel,
    input  wire [4:0] wr_addr,
    input  wire [7:0] data_in,

    input  wire       start,

    input  wire [5:0] rd_addr,
    output wire [7:0] data_out,

    output wire       done,
    output wire       busy
);

    // Q, K, V: 4 x 8 signed INT8 = 256 bits each
    reg [255:0] Q_reg;
    reg [255:0] K_reg;
    reg [255:0] V_reg;

    // Snapshot inputs when computation begins.
    // This prevents writes from changing an active operation.
    reg [255:0] Q_active;
    reg [255:0] K_active;
    reg [255:0] V_active;

    // O: 4 x 8 signed INT16 = 512 bits
    wire [511:0] O_internal;
    reg  [511:0] O_reg;

    reg core_start;
    wire core_done;
    wire core_busy;

    reg done_reg;
    reg running;

    assign done = done_reg;
    assign busy = running;

    // Read one output byte at a time
    assign data_out = O_reg[rd_addr*8 +: 8];

    // Input registers
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            Q_reg <= 256'd0;
            K_reg <= 256'd0;
            V_reg <= 256'd0;
        end
        else if (wr_en && !running && !start) begin
            case (matrix_sel)
                2'd0: Q_reg[wr_addr*8 +: 8] <= data_in;
                2'd1: K_reg[wr_addr*8 +: 8] <= data_in;
                2'd2: V_reg[wr_addr*8 +: 8] <= data_in;
                default: ;
            endcase
        end
    end

    // Existing attention accelerator
    attention_top u_attention (
        .clk(clk),
        .rst_n(rst_n),
        .start(core_start),

        .Q(Q_active),
        .K(K_active),
        .V(V_active),

        .O(O_internal),
        .done(core_done),
        .busy(core_busy)
    );

    // Wrapper controller
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            Q_active   <= 256'd0;
            K_active   <= 256'd0;
            V_active   <= 256'd0;
            O_reg      <= 512'd0;

            core_start <= 1'b0;
            done_reg   <= 1'b0;
            running    <= 1'b0;
        end
        else begin
            core_start <= 1'b0;
            done_reg   <= 1'b0;

            if (!running && start) begin
                Q_active <= Q_reg;
                K_active <= K_reg;
                V_active <= V_reg;

                core_start <= 1'b1;
                running <= 1'b1;
            end
            else if (running && core_done) begin
                O_reg <= O_internal;
                running <= 1'b0;
                done_reg <= 1'b1;
            end
        end
    end

endmodule
