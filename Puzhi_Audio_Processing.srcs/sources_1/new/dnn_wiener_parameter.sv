`timescale 1ns / 1ps

module dnn_wiener_parameter (
    input  logic        clk,
    input  logic        aresetn,
    input  logic        frame_valid,
    input  logic [31:0] frame_power,
    input  logic [31:0] noise_power,
    output logic [15:0] alpha_q15
);
    logic [31:0] signal_power;
    logic [15:0] feature_q15;
    logic [15:0] hidden_0;
    logic [15:0] hidden_1;
    logic [17:0] weighted_hidden_0;
    logic [16:0] alpha_unclamped;

    // The ReLU layer maps the measured signal-to-noise feature to a Q1.15
    // Wiener subtraction factor; alpha is refreshed once per audio frame.
    always_comb begin
        signal_power = (frame_power > noise_power) ?
                       frame_power - noise_power : 32'd0;

        hidden_0 = (feature_q15 > 16'd4096) ?
                   feature_q15 - 16'd4096 : 16'd0;
        hidden_1 = (feature_q15 > 16'd16384) ?
                   feature_q15 - 16'd16384 : 16'd0;
        weighted_hidden_0 = hidden_0 + (hidden_0 << 1);
        alpha_unclamped = 17'd30000 -
                          (weighted_hidden_0 >> 2) -
                          (hidden_1 >> 2);
    end

    q15_ratio u_signal_fraction (
        .numerator   (signal_power),
        .denominator (frame_power),
        .ratio_q15   (feature_q15)
    );

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn)
            alpha_q15 <= 16'd24576;
        else if (frame_valid) begin
            if (alpha_unclamped < 17'd8192)
                alpha_q15 <= 16'd8192;
            else if (alpha_unclamped > 17'd29491)
                alpha_q15 <= 16'd29491;
            else
                alpha_q15 <= alpha_unclamped[15:0];
        end
    end
endmodule
