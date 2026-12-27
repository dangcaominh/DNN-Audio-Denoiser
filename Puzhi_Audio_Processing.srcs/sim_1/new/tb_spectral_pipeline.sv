`timescale 1ns / 1ps

module tb_spectral_pipeline;
    logic clk = 0;
    logic aresetn = 0;
    logic [15:0] pcm_data = 0;
    logic pcm_valid = 0;
    logic pcm_last = 0;
    logic pcm_ready;
    logic [31:0] stft_data;
    logic stft_valid;
    logic stft_last;
    logic stft_ready;
    logic [47:0] feature_data;
    logic feature_valid;
    logic feature_last;
    logic feature_ready;
    logic [47:0] dnn_data;
    logic dnn_valid;
    logic dnn_last;
    logic dnn_ready;
    logic [31:0] mask_data;
    logic mask_valid;
    logic mask_last;
    logic mask_ready;
    logic [15:0] pcm_out;
    logic pcm_out_valid;
    logic pcm_out_last;
    integer send_index = 0;
    integer receive_index = 0;
    integer output_magnitude;
    integer output_peak = 0;

    function automatic integer make_sample(input integer sample_index);
        real phase;
        begin
            phase = 2.0 * 3.141592653589793 * 1000.0 * sample_index / 16000.0;
            make_sample = $rtoi(10000.0 * $sin(phase));
        end
    endfunction

    always #5 clk = ~clk;

    axis_stft_512 u_stft (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(pcm_data), .s_axis_tvalid(pcm_valid),
        .s_axis_tlast(pcm_last), .s_axis_tready(pcm_ready),
        .m_axis_tdata(stft_data), .m_axis_tvalid(stft_valid),
        .m_axis_tlast(stft_last), .m_axis_tready(stft_ready)
    );
    axis_spectral_features u_features (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(stft_data), .s_axis_tvalid(stft_valid),
        .s_axis_tlast(stft_last), .s_axis_tready(stft_ready),
        .m_axis_tdata(feature_data), .m_axis_tvalid(feature_valid),
        .m_axis_tlast(feature_last), .m_axis_tready(feature_ready)
    );
    axis_dnn_spectral_mask u_dnn (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(feature_data), .s_axis_tvalid(feature_valid),
        .s_axis_tlast(feature_last), .s_axis_tready(feature_ready),
        .m_axis_tdata(dnn_data), .m_axis_tvalid(dnn_valid),
        .m_axis_tlast(dnn_last), .m_axis_tready(dnn_ready)
    );
    axis_spectral_mask u_mask (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(dnn_data), .s_axis_tvalid(dnn_valid),
        .s_axis_tlast(dnn_last), .s_axis_tready(dnn_ready),
        .m_axis_tdata(mask_data), .m_axis_tvalid(mask_valid),
        .m_axis_tlast(mask_last), .m_axis_tready(mask_ready)
    );
    axis_istft_512 u_istft (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(mask_data), .s_axis_tvalid(mask_valid),
        .s_axis_tlast(mask_last), .s_axis_tready(mask_ready),
        .m_axis_tdata(pcm_out), .m_axis_tvalid(pcm_out_valid),
        .m_axis_tlast(pcm_out_last), .m_axis_tready(1'b1)
    );

    always @(negedge clk) begin
        if (!aresetn) begin
            pcm_valid = 0;
            pcm_last = 0;
            pcm_data = 0;
        end else if (send_index < 512) begin
            pcm_valid = 1;
            pcm_data = make_sample(send_index);
            pcm_last = (send_index == 511);
        end else begin
            pcm_valid = 0;
            pcm_last = 0;
        end
    end

    always @(posedge clk) begin
        if (pcm_valid && pcm_ready)
            send_index <= send_index + 1;
        if (pcm_out_valid) begin
            if (receive_index >= 256) begin
                output_magnitude = $signed(pcm_out);
                if (output_magnitude < 0)
                    output_magnitude = -output_magnitude;
                if (output_magnitude > output_peak)
                    output_peak = output_magnitude;
            end
            if (pcm_out_last !== (receive_index == 511))
                $fatal(1, "incorrect pipeline output TLAST position");
            if (receive_index == 511) begin
                if (output_peak < 1000)
                    $fatal(1, "trained pipeline suppressed the output frame");
                $display("PASS: visible STFT/DNN/mask/iSTFT stream, frame length, and nonzero output");
                $finish;
            end
            receive_index <= receive_index + 1;
        end
    end

    initial begin
        repeat (4) @(negedge clk);
        aresetn = 1;
        repeat (100000) @(posedge clk);
        $fatal(1, "timed out waiting for the denoised output frame");
    end
endmodule
