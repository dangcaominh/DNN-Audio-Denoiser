module axis_wiener_filter (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    input  wire [1:0]  s_axis_tkeep,
    output wire        s_axis_tready,
    output reg  [15:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    output reg         m_axis_tlast,
    output reg  [1:0]  m_axis_tkeep,
    input  wire        m_axis_tready
);
    wire signed [15:0] denoised_sample;
    wire sample_take;
    wire advance;

    assign advance = m_axis_tready || !m_axis_tvalid;
    assign s_axis_tready = advance;
    assign sample_take = s_axis_tvalid && s_axis_tready;

    adaptive_wiener_filter u_adaptive_wiener_filter (
        .clk             (aclk),
        .aresetn         (aresetn),
        .sample_valid    (sample_take),
        .noisy_sample    (s_axis_tdata),
        .denoised_sample (denoised_sample)
    );

    always @(posedge aclk) begin
        if (!aresetn) begin
            m_axis_tdata <= 16'b0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast <= 1'b0;
            m_axis_tkeep <= 2'b0;
        end else if (advance) begin
            m_axis_tvalid <= sample_take;
            if (sample_take) begin
                m_axis_tdata <= denoised_sample;
                m_axis_tlast <= s_axis_tlast;
                m_axis_tkeep <= s_axis_tkeep;
            end
        end
    end
endmodule
