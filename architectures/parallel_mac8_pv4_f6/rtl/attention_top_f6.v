`timescale 1ns / 1ps

module attention_top_f6 (

    input wire clk,
    input wire rst_n,
    input wire start,

    // Input matrix write interface

    input wire wr_en,
    input wire [1:0] matrix_sel,
    input wire [7:0] wr_addr,
    input wire [7:0] wr_data,

    // Control outputs

    output reg done,
    output reg busy,
    output reg overflow,

    // Intermediate verification interfaces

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

    // ========================================
    // BANKED MEMORY INTERFACE
    // ========================================

    wire q_en;
    wire k_en;
    wire v_en;

    wire [4:0] q_addr;
    wire [4:0] k_addr;

    wire [2:0] v_group;
    wire [2:0] v_col;

    wire [63:0] q_data;
    wire [63:0] k_data;

    wire [31:0] v_data;

    // ========================================
    // Q, K AND V MATRIX STORAGE
    // ========================================

    matrix_memory_f6 u_memory (

        .clk(clk),

        // Ignore writes while computing or starting

        .wr_en(
            rst_n &&
            !busy &&
            !start &&
            wr_en
        ),

        .matrix_sel(matrix_sel),

        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .q_en(q_en),
        .k_en(k_en),
        .v_en(v_en),

        .q_addr(q_addr),
        .k_addr(k_addr),

        .v_group(v_group),
        .v_col(v_col),

        .q_data(q_data),
        .k_data(k_data),

        .v_data(v_data)

    );

    // ========================================
    // PIPELINE ROW TRACKING
    // ========================================

    reg [5:0] next_row;

    reg [4:0] m_row;
    reg [4:0] s_row;
    reg [4:0] p_row;
    reg [4:0] v_row;

    reg m_active;
    reg s_active;
    reg p_active;
    reg v_active;

    reg m_ready;
    reg s_ready;
    reg p_ready;

    wire m_done;
    wire s_done;
    wire p_done;
    wire v_done;

    wire m_busy;
    wire s_busy;
    wire p_busy;
    wire v_busy;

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
    // STAGE VALID SIGNALS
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
    // STAGE 1: MEMORY-CONNECTED MAC8
    // ========================================

    matrix_multiplier_f6 u_matrix (

        .clk(clk),
        .rst_n(rst_n),

        .start(m_start),

        .query_row(next_row[4:0]),

        .q_en(q_en),
        .k_en(k_en),

        .q_addr(q_addr),
        .k_addr(k_addr),

        .q_data(q_data),
        .k_data(k_data),

        .scores(row_scores),

        .done(m_done),
        .busy(m_busy)

    );

    // ========================================
    // STAGE 2: SCALING
    // ========================================

    scaling_unit_f6 u_scale (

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

    softmax_unit_f6 u_softmax (

        .clk(clk),
        .rst_n(rst_n),

        .valid_in(p_start),

        .scores(row_scaled_scores),

        .probs(row_probs),

        .valid_out(p_done),

        .busy(p_busy)

    );

    // ========================================
    // STAGE 4: MEMORY-CONNECTED PV4
    // ========================================

    attention_value_multiplier_f6 u_value (

        .clk(clk),
        .rst_n(rst_n),

        .start(v_start),

        .P(row_probs),

        .v_en(v_en),

        .v_group(v_group),
        .v_col(v_col),

        .v_data(v_data),

        .O(row_output),

        .done(v_done),

        .busy(v_busy)

    );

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

            // =================================
            // INITIALIZE NEW COMPUTATION
            // =================================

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

                // =============================
                // CONSUME COMPLETED ROWS
                // =============================

                if (s_start)

                    m_ready <= 0;

                if (p_start)

                    s_ready <= 0;

                if (v_start)

                    p_ready <= 0;

                // =============================
                // START MATRIX MULTIPLIER
                // =============================

                if (m_start) begin

                    m_active <= 1;

                    m_row <= next_row[4:0];

                    next_row <= next_row + 1'b1;

                end

                // =============================
                // START SCALING
                // =============================

                if (s_start) begin

                    s_active <= 1;

                    s_row <= m_row;

                end

                // =============================
                // START SOFTMAX
                // =============================

                if (p_start) begin

                    p_active <= 1;

                    p_row <= s_row;

                end

                // =============================
                // START PV4
                // =============================

                if (v_start) begin

                    v_active <= 1;

                    v_row <= p_row;

                end

                // =============================
                // MATRIX COMPLETION
                // =============================

                if (score_valid) begin

                    m_active <= 0;

                    m_ready <= 1;

                end

                // =============================
                // SCALING COMPLETION
                // =============================

                if (scaled_valid) begin

                    s_active <= 0;

                    s_ready <= 1;

                    overflow <=

                        overflow | s_overflow;

                end

                // =============================
                // SOFTMAX COMPLETION
                // =============================

                if (prob_valid) begin

                    p_active <= 0;

                    p_ready <= 1;

                end

                // =============================
                // PV4 COMPLETION
                // =============================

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