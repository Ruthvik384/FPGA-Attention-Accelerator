module dot_product #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH = 32,
    parameter VECTOR_LEN = 8
)(
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire signed [DATA_WIDTH*VECTOR_LEN-1:0] q_vector,
    input wire signed [DATA_WIDTH*VECTOR_LEN-1:0] k_vector,

    output wire signed [ACC_WIDTH-1:0] result,
    output reg result_valid,
    output wire busy
);

    localparam IDLE  = 2'd0;
    localparam CLEAR = 2'd1;
    localparam MAC   = 2'd2;
    localparam DONE  = 2'd3;

    localparam COUNT_WIDTH =
        (VECTOR_LEN > 1) ? $clog2(VECTOR_LEN) : 1;

    reg [1:0] state;
    reg [COUNT_WIDTH-1:0] index;

    wire signed [DATA_WIDTH-1:0] q_element;
    wire signed [DATA_WIDTH-1:0] k_element;

    wire signed [ACC_WIDTH-1:0] acc_out;

    wire mac_enable = (state == MAC);
    wire mac_clear  = (state == CLEAR);

    assign busy = (state != IDLE);

    // Select current vector elements
    assign q_element =
        q_vector[index*DATA_WIDTH +: DATA_WIDTH];

    assign k_element =
        k_vector[index*DATA_WIDTH +: DATA_WIDTH];

    // Instantiate existing MAC unit
    mac_unit #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) mac_inst (
        .clk(clk),
        .rst_n(rst_n),
        .enable(mac_enable),
        .clear_acc(mac_clear),
        .a(q_element),
        .b(k_element),
        .acc_out(acc_out)
    );

    assign result = acc_out;

    // FSM controller
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            index <= 0;
            result_valid <= 0;
        end
        else begin
            result_valid <= 0;

            case (state)

                IDLE: begin
                    if (start) begin
                        index <= 0;
                        state <= CLEAR;
                    end
                end

                CLEAR: begin
                    index <= 0;
                    state <= MAC;
                end

                MAC: begin
                    if (index == VECTOR_LEN-1) begin
                        state <= DONE;
                    end
                    else begin
                        index <= index + 1'b1;
                    end
                end

                DONE: begin
                    result_valid <= 1;
                    state <= IDLE;
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule
