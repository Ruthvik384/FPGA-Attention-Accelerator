`timescale 1ns / 1ps

module attention_top_f5 (
    input wire clk, rst_n, start,
    input wire [2047:0] Q, K, V,

    output reg [4095:0] O,
    output reg done, busy, overflow,

    output wire score_valid,
    output wire scaled_valid,
    output wire prob_valid,
    output wire row_valid,

    output wire [4:0] score_row_index,
    output wire [4:0] scaled_row_index,
    output wire [4:0] prob_row_index,
    output wire [4:0] row_index,

    output wire [1023:0] row_scores,
    output wire [1023:0] row_scaled_scores,
    output wire [543:0] row_probs,
    output wire [127:0] row_output
);

    // Input storage
    reg [2047:0] q_reg, k_reg, v_reg;

    // Next query row to issue
    reg [5:0] next_row;

    // Row identifiers for individual stages
    reg [4:0] m_row, s_row, p_row, v_row;

    // Active-stage flags
    reg m_active, s_active, p_active, v_active;

    // Completed rows waiting for consumption
    reg m_ready, s_ready, p_ready;

    wire m_done, s_done, p_done, v_done;
    wire m_busy, s_busy, p_busy, v_busy;
    wire s_overflow;

    // ========================================
    // PIPELINE HANDSHAKE CONTROL
    // ========================================

    wire v_start =
        busy &&
        !v_active &&
        !v_busy &&
        p_ready;

    wire p_start =
        busy &&
        !p_active &&
        !p_busy &&
        s_ready &&
        (!p_ready || v_start);

    wire s_start =
        busy &&
        !s_active &&
        !s_busy &&
        m_ready &&
        (!s_ready || p_start);

    wire m_start =
        busy &&
        !m_active &&
        !m_busy &&
        (next_row < 6'd32) &&
        (!m_ready || s_start);

    // ========================================
    // INTERMEDIATE VERIFICATION INTERFACES
    // ========================================

    assign score_valid  = m_active && m_done;
    assign scaled_valid = s_active && s_done;
    assign prob_valid   = p_active && p_done;
    assign row_valid    = v_active && v_done;

    assign score_row_index  = m_row;
    assign scaled_row_index = s_row;
    assign prob_row_index   = p_row;
    assign row_index        = v_row;

    // ========================================
    // STAGE 1: MAC8 MATRIX MULTIPLICATION
    // ========================================

    matrix_multiplier_f5 u_matrix (
        .clk(clk),
        .rst_n(rst_n),
        .start(m_start),

        .Q_row(q_reg[64*next_row[4:0]+:64]),
        .K(k_reg),

        .scores(row_scores),
        .done(m_done),
        .busy(m_busy)
    );

    // ========================================
    // STAGE 2: SCALING
    // ========================================

    scaling_unit_f5 u_scale (
        .clk(clk),
        .rst_n(rst_n),
        .start(s_start),

        .scores(row_scores),
        .scaled_scores(row_scaled_scores),

        .overflow(s_overflow),
        .done(s_done),
        .busy(s_busy)
    );

    // ========================================
    // STAGE 3: SOFTMAX
    // ========================================

    softmax_unit_f5 u_softmax (
        .clk(clk),
        .rst_n(rst_n),
        .valid_in(p_start),

        .scores(row_scaled_scores),
        .probs(row_probs),

        .valid_out(p_done),
        .busy(p_busy)
    );

    // ========================================
    // STAGE 4: PV4 MULTIPLICATION
    // ========================================

    attention_value_multiplier_f5 u_value (
        .clk(clk),
        .rst_n(rst_n),
        .start(v_start),

        .P(row_probs),
        .V(v_reg),
        .O(row_output),

        .done(v_done),
        .busy(v_busy)
    );

    // ========================================
    // INPUT CAPTURE
    // ========================================

    always @(posedge clk) begin
        if (!busy && start) begin
            q_reg <= Q;
            k_reg <= K;
            v_reg <= V;
        end
    end

    // ========================================
    // OUTPUT MATRIX STORAGE
    // ========================================

    genvar r;

    generate
        for (r = 0; r < 32; r = r + 1) begin: OUT_ROW

            always @(posedge clk or negedge rst_n) begin

                if (!rst_n)
                    O[128*r+:128] <= 0;

                else if (row_valid && v_row == r)
                    O[128*r+:128] <= row_output;

            end
        end
    endgenerate

    // ========================================
    // PIPELINE CONTROLLER
    // ========================================

    always @(posedge clk or negedge rst_n) begin

        if (!rst_n) begin

            done <= 0;
            busy <= 0;
            overflow <= 0;

            next_row <= 0;

            m_row <= 0;
            s_row <= 0;
            p_row <= 0;
            v_row <= 0;

            m_active <= 0;
            s_active <= 0;
            p_active <= 0;
            v_active <= 0;

            m_ready <= 0;
            s_ready <= 0;
            p_ready <= 0;

        end else begin

            done <= 0;

            if (!busy) begin

                if (start) begin

                    busy <= 1;
                    overflow <= 0;

                    next_row <= 0;

                    m_active <= 0;
                    s_active <= 0;
                    p_active <= 0;
                    v_active <= 0;

                    m_ready <= 0;
                    s_ready <= 0;
                    p_ready <= 0;

                end

            end else begin

                // ----------------------------
                // Consume completed rows
                // ----------------------------

                if (s_start)
                    m_ready <= 0;

                if (p_start)
                    s_ready <= 0;

                if (v_start)
                    p_ready <= 0;

                // ----------------------------
                // Start independent stages
                // ----------------------------

                if (m_start) begin

                    m_active <= 1;
                    m_row <= next_row[4:0];

                    next_row <= next_row + 1'b1;

                end

                if (s_start) begin

                    s_active <= 1;
                    s_row <= m_row;

                end

                if (p_start) begin

                    p_active <= 1;
                    p_row <= s_row;

                end

                if (v_start) begin

                    v_active <= 1;
                    v_row <= p_row;

                end

                // ----------------------------
                // Matrix completion
                // ----------------------------

                if (score_valid) begin

                    m_active <= 0;
                    m_ready <= 1;

                end

                // ----------------------------
                // Scaling completion
                // ----------------------------

                if (scaled_valid) begin

                    s_active <= 0;
                    s_ready <= 1;

                    overflow <= overflow | s_overflow;

                end

                // ----------------------------
                // Softmax completion
                // ----------------------------

                if (prob_valid) begin

                    p_active <= 0;
                    p_ready <= 1;

                end

                // ----------------------------
                // PV4 completion
                // ----------------------------

                if (row_valid) begin

                    v_active <= 0;

                    if (v_row == 5'd31) begin

                        busy <= 0;
                        done <= 1;

                    end

                end

            end

        end

    end

endmodule