`timescale 1ns / 1ps

module tb_awgn_scale;
    logic clk = 0, areset_n = 0, enable = 0;
    logic [15:0] sigma = 16'd1638;          // Q2.14, ~0.1
    logic signed [15:0] noise_output;       // Q1.15
    logic ready;

    always #3.333 clk = ~clk;               // 150 MHz

    awgn_scale dut (.clk(clk), .areset_n(areset_n), .enable(enable),
                    .sigma(sigma), .noise_output(noise_output), .ready(ready));

    int  sent = 0, got = 0, neg = 0, tail = 0;
    real s1 = 0, s2 = 0, s4 = 0, lag = 0, prev = 0, x, mean, std;

    always @(posedge clk) begin
        if (areset_n && enable) sent++;
        if (areset_n && ready) begin
            x = $itor(noise_output);
            got++;
            s1 += x; s2 += x*x; s4 += x*x*x*x; lag += x*prev; prev = x;
            if (x < 0) neg++;
            if (x > 9830.0 || x < -9830.0) tail++;
        end
    end

    initial begin
        repeat (5) @(negedge clk);
        areset_n = 1;
        repeat (200000) begin
            @(negedge clk);
            enable = ($urandom % 4) != 0;
        end
        @(negedge clk) enable = 0;
        repeat (10) @(negedge clk);

        mean = s1/got;
        std  = $sqrt(s2/got);
        $display("sent=%0d got=%0d", sent, got);
        $display("mean=%.1f (~0)  std=%.1f (~3277)", mean, std);
        $display("negative=%.3f (~0.5)", $itor(neg)/got);
        $display("kurtosis=%.3f (~3)", (s4/got)/((s2/got)*(s2/got)));
        $display("lag1=%.4f (~0)", lag/s2);
        $display("P(>3sigma)=%.5f (~0.0027)", $itor(tail)/got);
        if (sent == got && mean > -50 && mean < 50 && std > 3200 && std < 3350)
            $display("PASS");
        else
            $display("FAIL");
        $finish;
    end
endmodule