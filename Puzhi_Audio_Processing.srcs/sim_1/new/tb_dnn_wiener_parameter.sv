`timescale 1ns / 1ps

module tb_dnn_wiener_parameter;
    logic clk = 0;
    logic aresetn = 0;
    logic frame_valid = 0;
    logic [31:0] frame_power = 0;
    logic [31:0] noise_power = 0;
    logic [15:0] alpha_q15;
    logic [15:0] low_snr_alpha;
    logic [31:0] ratio_numerator = 0;
    logic [31:0] ratio_denominator = 0;
    logic [15:0] ratio_q15;

    always #5 clk = ~clk;

    dnn_wiener_parameter dut (
        .clk         (clk),
        .aresetn     (aresetn),
        .frame_valid (frame_valid),
        .frame_power (frame_power),
        .noise_power (noise_power),
        .alpha_q15   (alpha_q15)
    );

    q15_ratio ratio_dut (
        .numerator   (ratio_numerator),
        .denominator (ratio_denominator),
        .ratio_q15   (ratio_q15)
    );

    initial begin
        repeat (2) @(negedge clk);
        aresetn = 1;

        ratio_numerator = 32'd500000;
        ratio_denominator = 32'd1000000;
        #1;
        if (ratio_q15 != 16'd16384)
            $fatal(1, "Q1.15 ratio failed at 0.5");

        frame_power = 32'd1000;
        noise_power = 32'd1000;
        frame_valid = 1;
        @(negedge clk);
        low_snr_alpha = alpha_q15;
        frame_valid = 0;

        frame_power = 32'd1000000;
        noise_power = 32'd1000;
        frame_valid = 1;
        @(negedge clk);
        frame_valid = 0;

        if (low_snr_alpha <= alpha_q15)
            $fatal(1, "DNN parameter did not decrease at higher estimated SNR");
        if (low_snr_alpha > 16'd29491 || alpha_q15 < 16'd8192)
            $fatal(1, "DNN parameter outside the supported Q1.15 range");

        $display("PASS: alpha(low SNR)=%0d alpha(high SNR)=%0d",
                 low_snr_alpha, alpha_q15);
        $finish;
    end
endmodule
