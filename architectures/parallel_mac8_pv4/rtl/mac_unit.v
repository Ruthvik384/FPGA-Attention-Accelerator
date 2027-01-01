
`timescale 1ns / 1ps

(* use_dsp = "yes" *)
module mac_unit #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32
)(
    input wire clk,
    input wire rst_n,

    input wire enable,
    input wire clear_acc,

    input wire signed [DATA_WIDTH-1:0] a,
    input wire signed [DATA_WIDTH-1:0] b,

    output reg signed [ACC_WIDTH-1:0] acc_out
);

    // Full precision signed multiplication
    wire signed [(2*DATA_WIDTH)-1:0] product;

    assign product = a * b;

    // DSP-friendly multiply-accumulate
    // Synchronous active-low reset

    always @(posedge clk) begin

        if (!rst_n)
            acc_out <= 0;

        else if (clear_acc)
            acc_out <= 0;

        else if (enable)
            acc_out <= acc_out + product;

    end

endmodule
