`timescale 1ns / 1ps

module spectral_feature_extract (
    input  logic        clk,
    input  logic        aresetn,
    input  logic [31:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    input  logic        s_axis_tlast,
    output logic        s_axis_tready,
    output logic [47:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    output logic        m_axis_tlast,
    input  logic        m_axis_tready
);
    logic [16:0] noise_floor [0:511];
    logic [8:0] bin_index;
    logic advance;
    logic sample_take;
    logic [16:0] abs_real;
    logic [16:0] abs_imag;
    logic [17:0] magnitude_sum;
    logic [16:0] magnitude;
    logic [16:0] noise_current;
    logic [16:0] noise_next;
    logic [17:0] noise_sum;
    logic signed [7:0] magnitude_feature;
    logic signed [7:0] noise_feature;
    logic [17:0] noise_difference;
    integer index;

    function automatic logic signed [7:0] log_feature(input logic [16:0] value);
        logic [17:0] positive_value;
        logic [4:0] normalized;
        logic [7:0] exponent;
        logic [2:0] fraction;
        logic signed [10:0] feature_value;
        integer bit_number;
        begin
            positive_value = {1'b0, value} + 18'd1;
            exponent = 0;
            for (bit_number = 0; bit_number < 18; bit_number = bit_number + 1)
                if (positive_value[bit_number])
                    exponent = bit_number[7:0];
            if (exponent >= 3)
                normalized = positive_value >> (exponent - 3);
            else
                normalized = positive_value << (3 - exponent);
            fraction = normalized[2:0];
            feature_value = (($signed({1'b0, exponent}) <<< 3) +
                             $signed({1'b0, fraction}) - 11'sd64) <<< 1;
            if (feature_value < -11'sd127)
                log_feature = -8'sd127;
            else if (feature_value > 11'sd127)
                log_feature = 8'sd127;
            else
                log_feature = feature_value[7:0];
        end
    endfunction

    always_comb begin
        abs_real = s_axis_tdata[15] ?
                   {1'b0, -$signed(s_axis_tdata[15:0])} :
                   {1'b0, s_axis_tdata[15:0]};
        abs_imag = s_axis_tdata[31] ?
                   {1'b0, -$signed(s_axis_tdata[31:16])} :
                   {1'b0, s_axis_tdata[31:16]};
        magnitude_sum = {1'b0, abs_real} + {1'b0, abs_imag};
        magnitude = (magnitude_sum > 18'd65535) ? 17'h0ffff :
                    magnitude_sum[16:0];
        noise_current = noise_floor[bin_index];
        noise_difference = (magnitude < noise_current) ?
                           noise_current - magnitude :
                           magnitude - noise_current;
        noise_sum = {1'b0, noise_current} + (noise_difference >> 8);
        if (magnitude < noise_current)
            noise_next = noise_current - (noise_difference >> 4);
        else if (noise_sum > 18'd65535)
            noise_next = 17'h0ffff;
        else
            noise_next = noise_sum[16:0];
        if (noise_next == 0)
            noise_next = 17'd1;
        magnitude_feature = log_feature(magnitude);
        noise_feature = log_feature(noise_current);

        advance = m_axis_tready || !m_axis_tvalid;
        s_axis_tready = advance;
        sample_take = s_axis_tvalid && s_axis_tready;
    end

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            bin_index <= '0;
            m_axis_tdata <= '0;
            m_axis_tvalid <= 1'b0;
            m_axis_tlast <= 1'b0;
            for (index = 0; index < 512; index = index + 1)
                noise_floor[index] <= 17'd1;
        end else if (advance) begin
            m_axis_tvalid <= sample_take;
            if (sample_take) begin
                m_axis_tdata <= {
                    s_axis_tdata[31:16],
                    s_axis_tdata[15:0],
                    magnitude_feature,
                    noise_feature
                };
                m_axis_tlast <= s_axis_tlast;
                noise_floor[bin_index] <= noise_next;
                if (s_axis_tlast)
                    bin_index <= '0;
                else
                    bin_index <= bin_index + 1'b1;
            end
        end
    end
endmodule
