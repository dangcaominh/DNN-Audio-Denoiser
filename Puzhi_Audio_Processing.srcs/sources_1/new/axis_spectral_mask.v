module axis_spectral_mask (
    input  wire        aclk,
    input  wire        aresetn,
    input  wire [47:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,
    output reg  [31:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    output reg         m_axis_tlast,
    input  wire        m_axis_tready
);
    wire advance = m_axis_tready || !m_axis_tvalid;
    wire sample_take = s_axis_tvalid && s_axis_tready;
    wire signed [15:0] real_value = $signed(s_axis_tdata[31:16]);
    wire signed [15:0] imag_value = $signed(s_axis_tdata[47:32]);
    wire signed [15:0] mask_value = $signed({1'b0, s_axis_tdata[14:8], 8'b0});
    wire signed [31:0] real_product = real_value * mask_value;
    wire signed [31:0] imag_product = imag_value * mask_value;
    wire signed [32:0] real_scaled = $signed({{1{real_product[31]}}, real_product}) >>> 15;
    wire signed [32:0] imag_scaled = $signed({{1{imag_product[31]}}, imag_product}) >>> 15;

    assign s_axis_tready = advance;

    always @(posedge aclk) begin
        if (!aresetn) begin
            m_axis_tdata <= 32'b0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast <= 1'b0;
        end else if (advance) begin
            m_axis_tvalid <= sample_take;
            if (sample_take) begin
                if (real_scaled > 33'sd32767)
                    m_axis_tdata[15:0] <= 16'sh7FFF;
                else if (real_scaled < -33'sd32768)
                    m_axis_tdata[15:0] <= 16'sh8000;
                else
                    m_axis_tdata[15:0] <= real_scaled[15:0];
                if (imag_scaled > 33'sd32767)
                    m_axis_tdata[31:16] <= 16'sh7FFF;
                else if (imag_scaled < -33'sd32768)
                    m_axis_tdata[31:16] <= 16'sh8000;
                else
                    m_axis_tdata[31:16] <= imag_scaled[15:0];
                m_axis_tlast <= s_axis_tlast;
            end
        end
    end
endmodule
