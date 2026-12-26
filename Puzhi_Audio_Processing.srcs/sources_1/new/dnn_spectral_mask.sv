`timescale 1ns / 1ps

module dnn_spectral_mask (
    input  logic        clk,
    input  logic        aresetn,
    input  logic [47:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    input  logic        s_axis_tlast,
    output logic        s_axis_tready,
    output logic [47:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    output logic        m_axis_tlast,
    input  logic        m_axis_tready
);
    typedef enum logic [1:0] {ACCEPT_INPUT, CALCULATE_HIDDEN, CALCULATE_MASK, HOLD_OUTPUT} state_t;
    state_t state;

    logic signed [7:0] weight0 [0:31];
    logic signed [7:0] weight1 [0:31];
    logic signed [31:0] bias0 [0:31];
    logic signed [7:0] weight_out [0:31];
    logic signed [31:0] bias_out [0:0];
    logic [7:0] hidden [0:31];
    logic [7:0] hidden_next [0:31];
    logic signed [31:0] hidden_acc [0:31];
    logic signed [15:0] product0;
    logic signed [15:0] product1;
    logic signed [31:0] output_acc;
    logic signed [31:0] output_product;
    logic signed [31:0] mask_unclamped;
    logic [6:0] mask_q7;
    logic signed [7:0] feature_magnitude;
    logic signed [7:0] feature_noise;
    logic [31:0] saved_complex;
    logic saved_last;
    integer index;

    initial begin
        $readmemh("dnn_w0.mem", weight0);
        $readmemh("dnn_w1.mem", weight1);
        $readmemh("dnn_b0.mem", bias0);
        $readmemh("dnn_wo.mem", weight_out);
        $readmemh("dnn_bo.mem", bias_out);
    end

    always_comb begin
        feature_magnitude = $signed(s_axis_tdata[15:8]);
        feature_noise = $signed(s_axis_tdata[7:0]);
        for (integer neuron = 0; neuron < 32; neuron = neuron + 1) begin
            product0 = feature_magnitude * weight0[neuron];
            product1 = feature_noise * weight1[neuron];
            hidden_acc[neuron] = $signed(product0) + $signed(product1) +
                                 bias0[neuron];
            if (hidden_acc[neuron] <= 0)
                hidden_next[neuron] = 8'd0;
            else if ((hidden_acc[neuron] >>> 7) > 127)
                hidden_next[neuron] = 8'd127;
            else
                hidden_next[neuron] = hidden_acc[neuron] >>> 7;
        end

        output_acc = bias_out[0];
        for (integer output_neuron = 0; output_neuron < 32; output_neuron = output_neuron + 1) begin
            output_product = $signed({1'b0, hidden[output_neuron]}) *
                             $signed(weight_out[output_neuron]);
            output_acc = output_acc + output_product;
        end
        mask_unclamped = output_acc >>> 7;
        if (mask_unclamped < 0)
            mask_q7 = 7'd0;
        else if (mask_unclamped > 127)
            mask_q7 = 7'd127;
        else
            mask_q7 = mask_unclamped[6:0];

        s_axis_tready = (state == ACCEPT_INPUT);
    end

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            state <= ACCEPT_INPUT;
            saved_complex <= '0;
            saved_last <= 1'b0;
            m_axis_tdata <= '0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast <= 1'b0;
            for (index = 0; index < 32; index = index + 1)
                hidden[index] <= '0;
        end else begin
            case (state)
                ACCEPT_INPUT: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        saved_complex <= s_axis_tdata[47:16];
                        saved_last <= s_axis_tlast;
                        state <= CALCULATE_HIDDEN;
                    end
                end
                CALCULATE_HIDDEN: begin
                    for (index = 0; index < 32; index = index + 1)
                        hidden[index] <= hidden_next[index];
                    state <= CALCULATE_MASK;
                end
                CALCULATE_MASK: begin
                    m_axis_tdata <= {saved_complex, 1'b0, mask_q7, 8'b0};
                    m_axis_tvalid <= 1'b1;
                    m_axis_tlast <= saved_last;
                    state <= HOLD_OUTPUT;
                end
                HOLD_OUTPUT: begin
                    if (m_axis_tready) begin
                        m_axis_tvalid <= 1'b0;
                        state <= ACCEPT_INPUT;
                    end
                end
                default: state <= ACCEPT_INPUT;
            endcase
        end
    end
endmodule
