`timescale 1ns / 1ps

module istft_512_backend (
    input  logic        clk,
    input  logic        aresetn,
    input  logic [31:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    input  logic        s_axis_tlast,
    output logic        s_axis_tready,
    output logic [15:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    output logic        m_axis_tlast,
    input  logic        m_axis_tready
);
    typedef enum logic [1:0] {LOAD_IFFT, CAPTURE_IFFT, SEND_PCM} state_t;
    state_t state;

    logic signed [15:0] time_mem [0:511];
    logic signed [15:0] overlap_mem [0:255];
    logic [15:0] window_mem [0:511];
    logic [8:0] capture_count;
    logic [7:0] output_count;
    logic frame_final;

    logic fft_s_ready;
    logic [31:0] fft_m_data;
    logic fft_m_valid;
    logic fft_m_last;
    logic fft_m_ready;
    logic signed [31:0] first_product;
    logic signed [31:0] tail_product;
    logic signed [31:0] first_sample_extended;
    logic signed [31:0] tail_sample_extended;
    logic signed [31:0] first_window_extended;
    logic signed [31:0] tail_window_extended;
    logic signed [15:0] first_windowed;
    logic signed [15:0] tail_windowed;
    logic signed [16:0] output_sum;
    logic signed [15:0] output_sample;
    integer index;

    initial
        $readmemh("sqrt_hann_512.mem", window_mem);

    always_comb begin
        s_axis_tready = (state == LOAD_IFFT) && fft_s_ready;
        fft_m_ready = (state == CAPTURE_IFFT);
        m_axis_tvalid = (state == SEND_PCM);
        m_axis_tlast = m_axis_tvalid && frame_final &&
                       (output_count == 8'd255);

        first_sample_extended = {{16{time_mem[output_count][15]}},
                                 time_mem[output_count]};
        tail_sample_extended = {{16{time_mem[output_count + 9'd256][15]}},
                                time_mem[output_count + 9'd256]};
        first_window_extended = {16'd0, window_mem[output_count]};
        tail_window_extended = {16'd0, window_mem[output_count + 9'd256]};
        first_product = first_sample_extended * first_window_extended;
        tail_product = tail_sample_extended * tail_window_extended;
        first_windowed = first_product >>> 15;
        tail_windowed = tail_product >>> 15;
        output_sum = $signed(first_windowed) +
                     $signed(overlap_mem[output_count]);
        if (output_sum > 17'sd32767)
            output_sample = 16'sh7FFF;
        else if (output_sum < -17'sd32768)
            output_sample = 16'sh8000;
        else
            output_sample = output_sum[15:0];
        m_axis_tdata = output_sample;
    end

    fft512_axis #(.INVERSE(1)) u_ifft (
        .clk             (clk),
        .aresetn         (aresetn),
        .s_axis_tdata    (s_axis_tdata),
        .s_axis_tvalid   (s_axis_tvalid && (state == LOAD_IFFT)),
        .s_axis_tlast    (s_axis_tlast),
        .s_axis_tready   (fft_s_ready),
        .m_axis_tdata    (fft_m_data),
        .m_axis_tvalid   (fft_m_valid),
        .m_axis_tlast    (fft_m_last),
        .m_axis_tready   (fft_m_ready)
    );

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            state <= LOAD_IFFT;
            capture_count <= '0;
            output_count <= '0;
            frame_final <= 1'b0;
            for (index = 0; index < 256; index = index + 1)
                overlap_mem[index] <= '0;
        end else begin
            case (state)
                LOAD_IFFT: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        if (capture_count == 9'd511) begin
                            capture_count <= '0;
                            output_count <= '0;
                            state <= CAPTURE_IFFT;
                        end else
                            capture_count <= capture_count + 1'b1;
                    end
                end
                CAPTURE_IFFT: begin
                    if (fft_m_valid && fft_m_ready) begin
                        time_mem[capture_count] <= $signed(fft_m_data[15:0]);
                        if ((capture_count == 9'd511) || fft_m_last) begin
                            frame_final <= fft_m_last;
                            capture_count <= '0;
                            output_count <= '0;
                            state <= SEND_PCM;
                        end else
                            capture_count <= capture_count + 1'b1;
                    end
                end
                SEND_PCM: begin
                    if (m_axis_tready) begin
                        overlap_mem[output_count] <= tail_windowed;
                        if (output_count == 8'd255) begin
                            output_count <= '0;
                            if (frame_final) begin
                                for (index = 0; index < 256; index = index + 1)
                                    overlap_mem[index] <= '0;
                                frame_final <= 1'b0;
                            end
                            state <= LOAD_IFFT;
                        end else
                            output_count <= output_count + 1'b1;
                    end
                end
                default: state <= LOAD_IFFT;
            endcase
        end
    end
endmodule
