`timescale 1ns / 1ps

module tb_fft512_roundtrip;
    logic clk = 0;
    logic aresetn = 0;
    logic [31:0] input_data = 0;
    logic input_valid = 0;
    logic input_last = 0;
    logic input_ready;
    logic [31:0] fft_data;
    logic fft_valid;
    logic fft_last;
    logic fft_ready;
    logic [31:0] output_data;
    logic output_valid;
    logic output_last;
    logic output_ready = 1;
    integer send_index = 0;
    integer receive_index = 0;
    integer sample_value;
    integer expected_sample;
    integer sample_error;
    integer input_sample;
    real phase;

    always #5 clk = ~clk;

    fft512_axis #(.INVERSE(0)) u_fft (
        .clk(clk), .aresetn(aresetn),
        .s_axis_tdata(input_data), .s_axis_tvalid(input_valid),
        .s_axis_tlast(input_last), .s_axis_tready(input_ready),
        .m_axis_tdata(fft_data), .m_axis_tvalid(fft_valid),
        .m_axis_tlast(fft_last), .m_axis_tready(fft_ready)
    );

    fft512_axis #(.INVERSE(1)) u_ifft (
        .clk(clk), .aresetn(aresetn),
        .s_axis_tdata(fft_data), .s_axis_tvalid(fft_valid),
        .s_axis_tlast(fft_last), .s_axis_tready(fft_ready),
        .m_axis_tdata(output_data), .m_axis_tvalid(output_valid),
        .m_axis_tlast(output_last), .m_axis_tready(output_ready)
    );

    always @(negedge clk) begin
        if (!aresetn) begin
            input_valid = 0;
            input_last = 0;
            input_data = 0;
        end else if (send_index < 512) begin
            input_valid = 1;
            phase = 2.0 * 3.141592653589793 * 1000.0 * send_index / 16000.0;
            input_sample = $rtoi(10000.0 * $sin(phase));
            input_data = {16'd0, input_sample[15:0]};
            input_last = (send_index == 511);
        end else begin
            input_valid = 0;
            input_last = 0;
        end
    end

    always @(posedge clk) begin
        if (input_valid && input_ready)
            send_index <= send_index + 1;
        if (output_valid && output_ready) begin
            sample_value = $signed(output_data[15:0]);
            phase = 2.0 * 3.141592653589793 * 1000.0 * receive_index / 16000.0;
            expected_sample = $rtoi(10000.0 * $sin(phase));
            sample_error = sample_value - expected_sample;
            if (sample_error < -300 || sample_error > 300)
                $fatal(1, "round-trip error at sample %0d: got=%0d expected=%0d",
                       receive_index, sample_value, expected_sample);
            if (output_last !== (receive_index == 511))
                $fatal(1, "incorrect output TLAST position");
            if (receive_index == 511) begin
                $display("PASS: 512-point sine FFT/IFFT round trip");
                $finish;
            end
            receive_index <= receive_index + 1;
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        aresetn = 1;
        repeat (20000) @(posedge clk);
        $fatal(1, "timed out waiting for the IFFT output frame");
    end
endmodule
