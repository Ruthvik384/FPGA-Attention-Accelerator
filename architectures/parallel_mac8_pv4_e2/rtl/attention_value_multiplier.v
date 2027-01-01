
`timescale 1ns / 1ps

module attention_value_multiplier (
    input wire clk,
    input wire rst_n,
    input wire start,

    // 4x4 unsigned 17-bit probabilities
    // 16 fractional bits
    input wire [271:0] P,

    // 4x8 signed INT8 values
    input wire [255:0] V,

    // 4x8 signed INT16 outputs
    output reg [511:0] O,

    output reg done,
    output wire busy
);

    // ==========================================
    // FSM
    // ==========================================

    localparam IDLE   = 2'd0;
    localparam RUN    = 2'd1;
    localparam FINISH = 2'd2;

    reg [1:0] state;

    assign busy = (state != IDLE);

    // ==========================================
    // Output scheduling
    // ==========================================

    reg [1:0] row;
    reg [2:0] col;

    reg [5:0] send_count;
    reg [5:0] recv_count;

    wire issue_valid;

    assign issue_valid =
        (state == RUN) && (send_count < 6'd32);

    // ==========================================
    // Stage 1: Operand selection
    // ==========================================

    reg signed [17:0] p0_reg;
    reg signed [17:0] p1_reg;
    reg signed [17:0] p2_reg;
    reg signed [17:0] p3_reg;

    reg signed [7:0] v0_reg;
    reg signed [7:0] v1_reg;
    reg signed [7:0] v2_reg;
    reg signed [7:0] v3_reg;

    reg valid_s1;

    always @(posedge clk) begin
        if (issue_valid) begin

            p0_reg <= $signed({
                1'b0, P[(row*4+0)*17 +: 17]
            });

            p1_reg <= $signed({
                1'b0, P[(row*4+1)*17 +: 17]
            });

            p2_reg <= $signed({
                1'b0, P[(row*4+2)*17 +: 17]
            });

            p3_reg <= $signed({
                1'b0, P[(row*4+3)*17 +: 17]
            });

            v0_reg <= $signed(
                V[(0*8+col)*8 +: 8]
            );

            v1_reg <= $signed(
                V[(1*8+col)*8 +: 8]
            );

            v2_reg <= $signed(
                V[(2*8+col)*8 +: 8]
            );

            v3_reg <= $signed(
                V[(3*8+col)*8 +: 8]
            );

        end
    end

    // ==========================================
    // Stage 2: Four parallel multipliers
    // ==========================================

    (* use_dsp = "yes" *)
    reg signed [25:0] product0;

    (* use_dsp = "yes" *)
    reg signed [25:0] product1;

    (* use_dsp = "yes" *)
    reg signed [25:0] product2;

    (* use_dsp = "yes" *)
    reg signed [25:0] product3;

    reg valid_s2;

    always @(posedge clk) begin
        if (valid_s1) begin

            product0 <= p0_reg * v0_reg;
            product1 <= p1_reg * v1_reg;
            product2 <= p2_reg * v2_reg;
            product3 <= p3_reg * v3_reg;

        end
    end

    // Explicit sign extension
    wire signed [31:0] product0_ext;
    wire signed [31:0] product1_ext;
    wire signed [31:0] product2_ext;
    wire signed [31:0] product3_ext;

    assign product0_ext =
        {{6{product0[25]}}, product0};

    assign product1_ext =
        {{6{product1[25]}}, product1};

    assign product2_ext =
        {{6{product2[25]}}, product2};

    assign product3_ext =
        {{6{product3[25]}}, product3};

    // ==========================================
    // Stage 3: First adder-tree level
    // ==========================================

    reg signed [31:0] sum01;
    reg signed [31:0] sum23;

    reg valid_s3;

    always @(posedge clk) begin
        if (valid_s2) begin

            sum01 <= product0_ext + product1_ext;
            sum23 <= product2_ext + product3_ext;

        end
    end

    // ==========================================
    // Stage 4: Final reduction
    // ==========================================

    reg signed [31:0] final_sum;

    reg valid_s4;

    always @(posedge clk) begin
        if (valid_s3) begin

            final_sum <= sum01 + sum23;

        end
    end

    // ==========================================
    // Stage 5: Rounding and saturation
    // ==========================================

    wire signed [31:0] rounded;

    assign rounded =
        (final_sum + 32'sd32768) >>> 16;

    wire signed [15:0] output_value;

    assign output_value =
        (rounded > 32'sd32767)  ? 16'sh7FFF :
        (rounded < -32'sd32768) ? 16'sh8000 :
        rounded[15:0];

    // ==========================================
    // Pipeline valid signals
    // ==========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin

            valid_s1 <= 1'b0;
            valid_s2 <= 1'b0;
            valid_s3 <= 1'b0;
            valid_s4 <= 1'b0;

        end
        else begin

            valid_s1 <= issue_valid;
            valid_s2 <= valid_s1;
            valid_s3 <= valid_s2;
            valid_s4 <= valid_s3;

        end
    end

    // ==========================================
    // Scheduler and output collection
    // ==========================================

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin

            state      <= IDLE;
            row        <= 0;
            col        <= 0;
            send_count <= 0;
            recv_count <= 0;
            O          <= 0;
            done       <= 0;

        end
        else begin

            done <= 1'b0;

            case (state)

                IDLE: begin

                    if (start) begin

                        row        <= 0;
                        col        <= 0;
                        send_count <= 0;
                        recv_count <= 0;
                        O          <= 0;

                        state <= RUN;

                    end
                end

                RUN: begin

                    // Issue one output computation
                    // every clock cycle

                    if (issue_valid) begin

                        send_count <= send_count + 1'b1;

                        if (col == 3'd7) begin

                            col <= 0;
                            row <= row + 1'b1;

                        end
                        else begin

                            col <= col + 1'b1;

                        end
                    end

                    // Collect completed results
                    // in row-major order

                    if (valid_s4) begin

                        O[recv_count*16 +: 16]
                            <= output_value;

                        recv_count <= recv_count + 1'b1;

                        if (recv_count == 6'd31)
                            state <= FINISH;

                    end
                end

                FINISH: begin

                    done  <= 1'b1;
                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                end

            endcase
        end
    end

endmodule
