`timescale 1ns / 1ps

module tb_adaptive_wiener_filter;
    logic clk = 0;
    logic aresetn = 0;
    logic sample_valid = 0;
    logic signed [15:0] noisy_sample = 0;
    logic signed [15:0] denoised_sample;

    always #5 clk = ~clk;

    adaptive_wiener_filter dut (
        .clk             (clk),
        .aresetn         (aresetn),
        .sample_valid    (sample_valid),
        .noisy_sample    (noisy_sample),
        .denoised_sample (denoised_sample)
    );

    initial begin
        repeat (2) @(negedge clk);
        aresetn = 1;

        @(negedge clk);
        noisy_sample = 16'sd12000;
        sample_valid = 1;
        #1;
        if (denoised_sample != 16'sd12000)
            $fatal(1, "Noise-free startup sample was not passed correctly");

        @(negedge clk);
        noisy_sample = -16'sd32768;
        #1;
        if (denoised_sample != -16'sd32768)
            $fatal(1, "Negative full-scale sample did not saturate correctly");

        @(negedge clk);
        sample_valid = 0;
        noisy_sample = 0;
        $display("PASS: adaptive Wiener sample scaling and saturation");
        $finish;
    end
endmodule
