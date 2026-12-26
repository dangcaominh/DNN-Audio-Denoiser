`timescale 1ns / 1ps

module tb_axis_pcm_bridge;
    logic clk = 0;
    logic aresetn = 0;
    logic [15:0] s_axis_tdata = 0;
    logic s_axis_tvalid = 0;
    logic s_axis_tlast = 0;
    logic s_axis_tready;
    logic noise_ready = 1;
    logic noise_enable;
    logic [15:0] pcm;
    logic add_ce;
    logic [16:0] sum = 0;
    logic [15:0] m_axis_tdata;
    logic m_axis_tvalid;
    logic m_axis_tlast;
    logic [1:0] m_axis_tkeep;
    logic m_axis_tready = 0;

    always #5 clk = ~clk;

    axis_pcm_bridge dut (
        .aclk          (clk),
        .aresetn       (aresetn),
        .s_axis_tdata  (s_axis_tdata),
        .s_axis_tvalid (s_axis_tvalid),
        .s_axis_tlast  (s_axis_tlast),
        .s_axis_tready (s_axis_tready),
        .noise_ready   (noise_ready),
        .noise_enable  (noise_enable),
        .pcm           (pcm),
        .add_ce        (add_ce),
        .sum           (sum),
        .m_axis_tdata  (m_axis_tdata),
        .m_axis_tvalid (m_axis_tvalid),
        .m_axis_tlast  (m_axis_tlast),
        .m_axis_tkeep  (m_axis_tkeep),
        .m_axis_tready (m_axis_tready)
    );

    initial begin
        repeat (2) @(negedge clk);
        aresetn = 1;

        @(negedge clk);
        s_axis_tdata = 16'd9000;
        s_axis_tvalid = 1;
        s_axis_tlast = 1;
        sum = 17'sd10000;

        @(negedge clk);
        s_axis_tvalid = 0;
        sum = 17'sd20000;
        #1;
        if (!m_axis_tvalid || m_axis_tdata != 16'd10000 ||
            !m_axis_tlast || m_axis_tkeep != 2'b11)
            $fatal(1, "PCM bridge failed to align and hold AXI output");

        m_axis_tready = 1;
        @(negedge clk);
        if (m_axis_tvalid)
            $fatal(1, "PCM bridge valid did not clear after downstream transfer");

        $display("PASS: PCM bridge sample alignment and backpressure");
        $finish;
    end
endmodule
