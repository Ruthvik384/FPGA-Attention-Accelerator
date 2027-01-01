
`timescale 1ns / 1ps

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

    // ==========================================
    // PARAMETERS
    // ==========================================

    localparam TOTAL_DOTS = N * N;

    localparam IDX_W =
        (N > 1) ? $clog2(N) : 1;

    // Counter must represent values 0 to TOTAL_DOTS

    localparam COUNT_W =
        $clog2(TOTAL_DOTS + 1);

    // ==========================================
    // FSM STATES
    // ==========================================

    localparam IDLE   = 2'd0;
    localparam RUN    = 2'd1;
    localparam FINISH = 2'd2;

    reg [1:0] state;

    // ==========================================
    // INPUT SCHEDULER REGISTERS
    // ==========================================

    reg [IDX_W-1:0] send_row;
    reg [IDX_W-1:0] send_col;

    reg [COUNT_W-1:0] send_count;

    // ==========================================
    // OUTPUT COLLECTOR REGISTER
    // ==========================================

    reg [COUNT_W-1:0] recv_count;

    // ==========================================
    // DOT PRODUCT INTERFACE
    // ==========================================

    wire signed [D*DATA_WIDTH-1:0] q_row;
    wire signed [D*DATA_WIDTH-1:0] k_row;

    wire signed [ACC_WIDTH-1:0] dot_result;

    wire dot_valid;
    wire dot_busy;
    wire dot_start;

    // Launch a new dot product every clock
    // until all N*N vector pairs are submitted.

    assign dot_start =
        (state == RUN) &&
        (send_count < TOTAL_DOTS);

    // ==========================================
    // ROW SELECTION
    // ==========================================

    // Row-major packed input matrices.
    // Element (i,k) occupies:
    // [(i*D+k)*DATA_WIDTH +: DATA_WIDTH]

    assign q_row =
        Q[(send_row*D*DATA_WIDTH)
          +: (D*DATA_WIDTH)];

    assign k_row =
        K[(send_col*D*DATA_WIDTH)
          +: (D*DATA_WIDTH)];

    // ==========================================
    // MAC8 PIPELINED DOT PRODUCT ENGINE
    // ==========================================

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

    // dot_busy is intentionally not used to
    // stall input scheduling.
    //
    // The MAC8 engine accepts new inputs
    // every clock cycle.

    assign busy = (state != IDLE);

    // ==========================================
    // MAIN CONTROLLER
    // ==========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            state      <= IDLE;

            send_row   <= 0;
            send_col   <= 0;

            send_count <= 0;
            recv_count <= 0;

            S          <= 0;
            done       <= 0;

        end
        else begin

            // Default: done is a one-cycle pulse

            done <= 0;

            case (state)

                // ==================================
                // IDLE
                // ==================================

                IDLE: begin

                    if (start) begin

                        send_row   <= 0;
                        send_col   <= 0;

                        send_count <= 0;
                        recv_count <= 0;

                        S          <= 0;

                        state      <= RUN;

                    end

                end

                // ==================================
                // RUN
                // ==================================

                RUN: begin

                    // ------------------------------
                    // INPUT SCHEDULER
                    // ------------------------------

                    if (dot_start) begin

                        send_count <= send_count + 1'b1;

                        // Advance through the score
                        // matrix in row-major order.

                        if (send_col == N-1) begin

                            send_col <= 0;

                            if (send_row == N-1) begin

                                send_row <= 0;

                            end
                            else begin

                                send_row <= send_row + 1'b1;

                            end

                        end
                        else begin

                            send_col <= send_col + 1'b1;

                        end

                    end

                    // ------------------------------
                    // OUTPUT COLLECTOR
                    // ------------------------------

                    if (dot_valid &&
                        (recv_count < TOTAL_DOTS)) begin

                        // Results arrive in the same
                        // order as the submitted inputs.

                        S[(recv_count*ACC_WIDTH)
                          +: ACC_WIDTH] <= dot_result;

                        recv_count <= recv_count + 1'b1;

                        // All score matrix elements
                        // have been received.

                        if (recv_count == TOTAL_DOTS-1) begin

                            state <= FINISH;

                        end

                    end

                end

                // ==================================
                // FINISH
                // ==================================

                FINISH: begin

                    done  <= 1'b1;
                    state <= IDLE;

                end

                // ==================================
                // DEFAULT
                // ==================================

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule
