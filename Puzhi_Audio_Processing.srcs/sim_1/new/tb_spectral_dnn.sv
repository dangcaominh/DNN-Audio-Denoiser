`timescale 1ns / 1ps

module tb_spectral_dnn;
    logic clk = 0;
    logic aresetn = 0;
    logic [31:0] spectrum_data = 0;
    logic spectrum_valid = 0;
    logic spectrum_last = 0;
    logic spectrum_ready;
    logic [47:0] feature_data;
    logic feature_valid;
    logic feature_last;
    logic feature_ready;
    logic [47:0] dnn_data;
    logic dnn_valid;
    logic dnn_last;
    logic dnn_ready;
    logic [31:0] masked_data;
    logic masked_valid;
    logic masked_last;
    logic masked_ready = 0;

    always #5 clk = ~clk;

    spectral_feature_extract u_features (
        .clk(clk), .aresetn(aresetn),
        .s_axis_tdata(spectrum_data), .s_axis_tvalid(spectrum_valid),
        .s_axis_tlast(spectrum_last), .s_axis_tready(spectrum_ready),
        .m_axis_tdata(feature_data), .m_axis_tvalid(feature_valid),
        .m_axis_tlast(feature_last), .m_axis_tready(feature_ready)
    );

    dnn_spectral_mask u_dnn (
        .clk(clk), .aresetn(aresetn),
        .s_axis_tdata(feature_data), .s_axis_tvalid(feature_valid),
        .s_axis_tlast(feature_last), .s_axis_tready(feature_ready),
        .m_axis_tdata(dnn_data), .m_axis_tvalid(dnn_valid),
        .m_axis_tlast(dnn_last), .m_axis_tready(dnn_ready)
    );

    axis_spectral_mask u_mask (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tdata(dnn_data), .s_axis_tvalid(dnn_valid),
        .s_axis_tlast(dnn_last), .s_axis_tready(dnn_ready),
        .m_axis_tdata(masked_data), .m_axis_tvalid(masked_valid),
        .m_axis_tlast(masked_last), .m_axis_tready(masked_ready)
    );

    initial begin
        repeat (3) @(negedge clk);
        aresetn = 1;
        @(negedge clk);
        spectrum_data = {16'd0, 16'd4096};
        spectrum_valid = 1;
        spectrum_last = 1;
        do @(posedge clk); while (!spectrum_ready);
        @(negedge clk);
        spectrum_valid = 0;
        spectrum_last = 0;

        wait (masked_valid);
        repeat (3) begin
            @(negedge clk);
            if (!masked_valid || masked_data[15:0] != 16'd4064 ||
                masked_data[31:16] != 0 || !masked_last)
                $fatal(1, "spectral DNN/mask output mismatch: data=%h last=%b valid=%b",
                       masked_data, masked_last, masked_valid);
        end
        masked_ready = 1;
        @(posedge clk);
        @(negedge clk);
        if (masked_valid)
            $fatal(1, "spectral output valid did not clear after transfer");
        $display("PASS: feature/DNN weight fallback/mask AXI flow");
        $finish;
    end

    initial begin
        repeat (100) @(posedge clk);
        $fatal(1, "timed out waiting for the spectral mask");
    end
endmodule
