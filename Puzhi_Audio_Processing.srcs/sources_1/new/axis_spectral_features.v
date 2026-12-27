module axis_spectral_features (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [31:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,
    output wire [47:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    output wire        m_axis_tlast,
    input  wire        m_axis_tready,
    output wire [47:0] trace_data,
    output wire        trace_valid,
    output wire        trace_ready,
    output wire        trace_last
);
    spectral_feature_extract u_spectral_feature_extract (
        .clk             (aclk),
        .aresetn         (aresetn),
        .s_axis_tdata    (s_axis_tdata),
        .s_axis_tvalid   (s_axis_tvalid),
        .s_axis_tlast    (s_axis_tlast),
        .s_axis_tready   (s_axis_tready),
        .m_axis_tdata    (m_axis_tdata),
        .m_axis_tvalid   (m_axis_tvalid),
        .m_axis_tlast    (m_axis_tlast),
        .m_axis_tready   (m_axis_tready)
    );
    assign trace_data = m_axis_tdata;
    assign trace_valid = m_axis_tvalid;
    assign trace_ready = m_axis_tready;
    assign trace_last = m_axis_tlast;
endmodule
