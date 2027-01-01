module matrix_multiplier #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32,
    parameter N          = 4,
    parameter D          = 8
)(
    input wire clk,
    input wire rst_n,
    input wire start,

    input wire [N*D*DATA_WIDTH-1:0] Q,
    input wire [N*D*DATA_WIDTH-1:0] K,

    output reg [N*N*ACC_WIDTH-1:0] S,
    output reg done,
    output wire busy
);

    localparam IDLE   = 2'd0;
    localparam LAUNCH = 2'd1;
    localparam WAIT   = 2'd2;
    localparam FINISH = 2'd3;

    localparam IDX_W = (N > 1) ? $clog2(N) : 1;

    reg [1:0] state;
    reg [IDX_W-1:0] row, col;

    wire [D*DATA_WIDTH-1:0] q_row;
    wire [D*DATA_WIDTH-1:0] k_row;

    wire signed [ACC_WIDTH-1:0] dot_result;
    wire dot_valid;
    wire dot_busy;

    wire dot_start = (state == LAUNCH);

    // Row-major packed matrices
    // Element (i,k) occupies bits:
    // [(i*D+k)*DATA_WIDTH +: DATA_WIDTH]

    assign q_row =
        Q[(row*D*DATA_WIDTH) +: (D*DATA_WIDTH)];

    assign k_row =
        K[(col*D*DATA_WIDTH) +: (D*DATA_WIDTH)];

    dot_product #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH),
        .VECTOR_LEN(D)
    ) dot_inst (
        .clk(clk),
        .rst_n(rst_n),
        .start(dot_start),
        .q_vector(q_row),
        .k_vector(k_row),
        .result(dot_result),
        .result_valid(dot_valid),
        .busy(dot_busy)
    );

    assign busy = (state != IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            row <= 0;
            col <= 0;
            S <= 0;
            done <= 0;
        end
        else begin
            done <= 0;

            case (state)

                IDLE: begin
                    if (start) begin
                        row <= 0;
                        col <= 0;
                        S <= 0;
                        state <= LAUNCH;
                    end
                end

                LAUNCH: begin
                    state <= WAIT;
                end

                WAIT: begin
                    if (dot_valid) begin

                        S[((row*N+col)*ACC_WIDTH)
                            +: ACC_WIDTH] <= dot_result;

                        if (col == N-1) begin
                            col <= 0;

                            if (row == N-1)
                                state <= FINISH;
                            else begin
                                row <= row + 1'b1;
                                state <= LAUNCH;
                            end
                        end
                        else begin
                            col <= col + 1'b1;
                            state <= LAUNCH;
                        end
                    end
                end

                FINISH: begin
                    done <= 1;
                    state <= IDLE;
                end

                default: state <= IDLE;

            endcase
        end
    end

endmodule