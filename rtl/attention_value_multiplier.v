module attention_value_multiplier (
    input wire clk,
    input wire rst_n,
    input wire start,

    // 4x4 unsigned 17-bit Q0.16 probabilities
    input wire [271:0] P,

    // 4x8 signed INT8 values
    input wire [255:0] V,

    // 4x8 signed INT16 outputs
    output reg [511:0] O,

    output reg done,
    output wire busy
);

    localparam IDLE   = 2'd0;
    localparam MAC    = 2'd1;
    localparam STORE  = 2'd2;
    localparam FINISH = 2'd3;

    reg [1:0] state;

    reg [1:0] row;
    reg [2:0] col;
    reg [1:0] k;

    reg signed [31:0] acc;

    // Select P[row][k]
    wire [16:0] p_element =
        P[(row*4+k)*17 +: 17];

    // Select V[k][col]
    wire signed [7:0] v_element =
        V[(k*8+col)*8 +: 8];

    // Explicitly extend unsigned P with a zero sign bit
    wire signed [17:0] p_signed =
        $signed({1'b0, p_element});

    // 18-bit signed x 8-bit signed
    wire signed [25:0] product =
        p_signed * v_element;

    // Signed 32-bit accumulation
    wire signed [31:0] product_ext =
        {{6{product[25]}}, product};

    wire signed [31:0] acc_next =
        acc + product_ext;

    // Round signed Q16 fractional result to integer.
    // Arithmetic shift implements floor after +0.5.
    wire signed [31:0] rounded =
        (acc + 32'sd32768) >>> 16;

    // Saturate to signed INT16
    wire signed [15:0] output_value =
        (rounded > 32767) ? 16'sh7FFF :
        (rounded < -32768) ? 16'sh8000 :
        rounded[15:0];

    assign busy = (state != IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            row <= 0;
            col <= 0;
            k <= 0;
            acc <= 0;
            O <= 0;
            done <= 0;
        end
        else begin
            done <= 0;

            case (state)

                IDLE: begin
                    if (start) begin
                        row <= 0;
                        col <= 0;
                        k <= 0;
                        acc <= 0;
                        O <= 0;
                        state <= MAC;
                    end
                end

                MAC: begin
                    acc <= acc_next;

                    if (k == 3)
                        state <= STORE;
                    else
                        k <= k + 1'b1;
                end

                STORE: begin
                    O[(row*8+col)*16 +: 16] <=
                        output_value;

                    acc <= 0;
                    k <= 0;

                    if (col == 7) begin
                        col <= 0;

                        if (row == 3)
                            state <= FINISH;
                        else begin
                            row <= row + 1'b1;
                            state <= MAC;
                        end
                    end
                    else begin
                        col <= col + 1'b1;
                        state <= MAC;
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
