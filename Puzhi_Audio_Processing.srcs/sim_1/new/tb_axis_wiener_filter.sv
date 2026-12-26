`timescale 1ns / 1ps

module tb_axis_wiener_filter;
    logic clk = 0;
    logic aresetn = 0;
    logic [15:0] s_axis_tdata = 0;
    logic s_axis_tvalid = 0;
    logic s_axis_tlast = 0;
    logic [1:0] s_axis_tkeep = 0;
    logic s_axis_tready;
    logic [15:0] m_axis_tdata;
    logic m_axis_tvalid;
    logic m_axis_tlast;
    logic [1:0] m_axis_tkeep;
    logic m_axis_tready = 0;

    always #5 clk = ~clk;

    axis_wiener_filter dut (
        .aclk          (clk),
        .aresetn       (aresetn),
        .s_axis_tdata  (s_axis_tdata),
        .s_axis_tvalid (s_axis_tvalid),
        .s_axis_tlast  (s_axis_tlast),
        .s_axis_tkeep  (s_axis_tkeep),
        .s_axis_tready (s_axis_tready),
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
        s_axis_tdata = 16'd1000;
        s_axis_tlast = 1;
        s_axis_tkeep = 2'b01;
        s_axis_tvalid = 1;

        @(negedge clk);
        s_axis_tvalid = 0;
        s_axis_tkeep = 2'b00;
        #1;
        if (!m_axis_tvalid || m_axis_tdata != 16'd1000 ||
            !m_axis_tlast || m_axis_tkeep != 2'b01)
            $fatal(1, "AXI output did not retain its accepted sample under stall");

        m_axis_tready = 1;
        @(negedge clk);
        if (m_axis_tvalid)
            $fatal(1, "AXI output valid did not clear after downstream transfer");

        $display("PASS: AXI Wiener wrapper backpressure and sideband");
        $finish;
    end
endmodule
