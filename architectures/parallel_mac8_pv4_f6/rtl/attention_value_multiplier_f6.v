`timescale 1ns / 1ps

module attention_value_multiplier_f6 (

    input wire clk,
    input wire rst_n,
    input wire start,

    // Softmax probability row

    input wire [543:0] P,

    // Banked V memory read interface

    output wire v_en,

    output wire [2:0] v_group,
    output wire [2:0] v_col,

    input wire [31:0] v_data,

    // Final output row

    output reg [127:0] O,

    output reg done,
    output reg busy

);

    // ========================================
    // PROBABILITY ROW STORAGE
    // ========================================

    reg [543:0] p_reg;

    reg [6:0] issue;

    // ========================================
    // V MEMORY ADDRESS GENERATION
    // ========================================

    assign v_en =

        rst_n &&
        busy &&
        (issue < 7'd64);

    assign v_col = issue[5:3];

    assign v_group = issue[2:0];

    // ========================================
    // PIPELINE VALID FLAGS AND TAGS
    // ========================================

    reg [4:0] valid;

    reg [5:0] tag0;
    reg [5:0] tag1;
    reg [5:0] tag2;
    reg [5:0] tag3;

    reg [2:0] tag4;

    // ========================================
    // FOUR PARALLEL MULTIPLIERS
    // ========================================

    (* use_dsp = "yes" *)
    reg signed [25:0] product [0:3];

    genvar g;

    generate

        for (g = 0; g < 4; g = g + 1)
        begin: LANE

            localparam [1:0] L = g;

            wire [4:0] lane_idx = {v_group, L};

            reg signed [17:0] p_read;

            always @(posedge clk) begin

                // Register probability operand
                // alongside the V memory request.

                if (v_en)

                    p_read <= $signed({

                        1'b0,

                        p_reg[17*lane_idx+:17]

                    });

                // Synchronous V read is now ready.

                if (busy && valid[0])

                    product[g] <=

                        p_read *

                        $signed(v_data[8*g+:8]);

            end

        end

    endgenerate

    // ========================================
    // ADDER TREE AND ACCUMULATOR
    // ========================================

    reg signed [26:0] pair_sum [0:1];

    reg signed [27:0] group_sum;

    reg signed [30:0] running_sum;

    reg signed [30:0] full_sum;

    // ========================================
    // FIXED-POINT ROUNDING
    // ========================================

    wire signed [31:0] rounded =

        (
            $signed({
                full_sum[30],
                full_sum
            }) + 32'sd32768
        ) >>> 16;

    // ========================================
    // DATAPATH
    // ========================================

    always @(posedge clk) begin

        // Capture probability row

        if (!busy && start)

            p_reg <= P;

        // Pairwise addition

        if (busy && valid[1]) begin

            pair_sum[0] <=

                product[0] + product[1];

            pair_sum[1] <=

                product[2] + product[3];

        end

        // Sum four products

        if (busy && valid[2])

            group_sum <=

                pair_sum[0] + pair_sum[1];

        // Accumulate eight groups

        if (busy && valid[3]) begin

            if (tag3[2:0] == 3'd0)

                running_sum <= group_sum;

            else if (tag3[2:0] == 3'd7)

                full_sum <=

                    running_sum + group_sum;

            else

                running_sum <=

                    running_sum + group_sum;

        end

    end

    // ========================================
    // PIPELINE CONTROLLER
    // ========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            O <= 0;

            done <= 0;
            busy <= 0;

            issue <= 0;
            valid <= 0;

            tag0 <= 0;
            tag1 <= 0;
            tag2 <= 0;
            tag3 <= 0;
            tag4 <= 0;

        end else begin

            done <= 0;

            if (!busy) begin

                valid <= 0;

                if (start) begin

                    busy <= 1;

                    issue <= 0;

                end

            end else begin

                // =============================
                // STAGE 1: MEMORY READ
                // =============================

                valid[0] <= v_en;

                if (v_en) begin

                    tag0 <= issue[5:0];

                    issue <= issue + 1'b1;

                end

                // =============================
                // STAGE 2: MULTIPLICATION
                // =============================

                valid[1] <= valid[0];

                if (valid[0])

                    tag1 <= tag0;

                // =============================
                // STAGE 3: PAIR SUM
                // =============================

                valid[2] <= valid[1];

                if (valid[1])

                    tag2 <= tag1;

                // =============================
                // STAGE 4: GROUP SUM
                // =============================

                valid[3] <= valid[2];

                if (valid[2])

                    tag3 <= tag2;

                // =============================
                // STAGE 5: FINAL ACCUMULATION
                // =============================

                valid[4] <=

                    valid[3] &&

                    tag3[2:0] == 3'd7;

                if (
                    valid[3] &&
                    tag3[2:0] == 3'd7
                )

                    tag4 <= tag3[5:3];

                // =============================
                // STORE OUTPUT ELEMENT
                // =============================

                if (valid[4]) begin

                    O[16*tag4+:16] <= rounded[15:0];

                    if (tag4 == 3'd7) begin

                        busy <= 0;

                        done <= 1;

                    end

                end

            end

        end

    end

endmodule