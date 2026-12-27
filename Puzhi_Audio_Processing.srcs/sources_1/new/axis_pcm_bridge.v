`timescale 1ns / 1ps

module axis_pcm_bridge (
    input  wire        aclk,
    input  wire        aresetn,
    // từ DMA MM2S
    input  wire [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    input  wire        s_axis_tlast,
    output wire        s_axis_tready,
    // sang AWGN và IP cộng
    input  wire        noise_ready,
    output wire        noise_enable,
    output wire [15:0] pcm,
    output wire        add_ce,
    input  wire [16:0] sum,
    // về DMA S2MM
    output reg  [15:0] m_axis_tdata,
    output reg         m_axis_tvalid,
    output reg         m_axis_tlast,
    output wire [1:0]  m_axis_tkeep,
    input  wire        m_axis_tready,
    output wire [15:0] trace_data,
    output wire        trace_valid,
    output wire        trace_ready,
    output wire        trace_last
);
    wire adv  = m_axis_tready | ~m_axis_tvalid;
    wire take = s_axis_tvalid & s_axis_tready;
    wire [15:0] noisy_pcm;

    assign s_axis_tready = adv & noise_ready;
    assign noise_enable  = 1'b1;
    assign pcm           = s_axis_tdata;
    assign add_ce        = adv;
    assign m_axis_tkeep  = 2'b11;
    assign trace_data  = m_axis_tdata;
    assign trace_valid = m_axis_tvalid;
    assign trace_ready = m_axis_tready;
    assign trace_last  = m_axis_tlast;

    assign noisy_pcm = (sum[16] == sum[15]) ? sum[15:0] :
                       sum[16] ? 16'h8000 : 16'h7FFF;

    always @(posedge aclk) begin
        if (!aresetn) begin
            m_axis_tvalid <= 1'b0;
            m_axis_tlast  <= 1'b0;
            m_axis_tdata  <= 16'b0;
        end else if (adv) begin
            m_axis_tvalid <= take;
            if (take) begin
                m_axis_tdata <= noisy_pcm;
                m_axis_tlast <= s_axis_tlast;
            end
        end
    end
endmodule