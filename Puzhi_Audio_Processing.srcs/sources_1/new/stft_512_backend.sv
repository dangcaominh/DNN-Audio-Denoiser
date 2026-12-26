`timescale 1ns / 1ps

module stft_512_backend (
    input  logic        clk,
    input  logic        aresetn,
    input  logic [15:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    input  logic        s_axis_tlast,
    output logic        s_axis_tready,
    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    output logic        m_axis_tlast,
    input  logic        m_axis_tready
);
    typedef enum logic [2:0] {
        COLLECT_FIRST, PAD_FIRST, COLLECT_HOP, PAD_HOP, LOAD_FFT, OUTPUT_FFT
    } state_t;
    state_t state;

    logic signed [15:0] sample_mem [0:511];
    logic [15:0] window_mem [0:511];
    logic [8:0] sample_count;
    logic [8:0] load_count;
    logic [8:0] output_count;
    logic frame_final;
    logic flush_after_frame;

    logic [31:0] fft_s_data;
    logic fft_s_valid;
    logic fft_s_ready;
    logic fft_s_last;
    logic [31:0] fft_m_data;
    logic fft_m_valid;
    logic fft_m_ready;
    logic fft_m_last;
    logic signed [31:0] window_product;
    logic signed [31:0] sample_extended;
    logic signed [31:0] window_extended;
    logic signed [15:0] windowed_sample;

    initial
        $readmemh("sqrt_hann_512.mem", window_mem);

    always_comb begin
        s_axis_tready = (state == COLLECT_FIRST) || (state == COLLECT_HOP);
        fft_s_valid = (state == LOAD_FFT);
        fft_s_last = fft_s_valid && frame_final && (load_count == 9'd511);
        sample_extended = {{16{sample_mem[load_count][15]}},
                           sample_mem[load_count]};
        window_extended = {16'd0, window_mem[load_count]};
        window_product = sample_extended * window_extended;
        windowed_sample = window_product >>> 15;
        fft_s_data = {16'd0, windowed_sample};

        m_axis_tdata = fft_m_data;
        m_axis_tvalid = (state == OUTPUT_FFT) && fft_m_valid;
        m_axis_tlast = m_axis_tvalid && fft_m_last;
        fft_m_ready = (state == OUTPUT_FFT) && m_axis_tready;
    end

    fft512_axis #(.INVERSE(0)) u_fft (
        .clk             (clk),
        .aresetn         (aresetn),
        .s_axis_tdata    (fft_s_data),
        .s_axis_tvalid   (fft_s_valid),
        .s_axis_tlast    (fft_s_last),
        .s_axis_tready   (fft_s_ready),
        .m_axis_tdata    (fft_m_data),
        .m_axis_tvalid   (fft_m_valid),
        .m_axis_tlast    (fft_m_last),
        .m_axis_tready   (fft_m_ready)
    );

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            state <= COLLECT_FIRST;
            sample_count <= '0;
            load_count <= '0;
            output_count <= '0;
            frame_final <= 1'b0;
            flush_after_frame <= 1'b0;
        end else begin
            case (state)
                COLLECT_FIRST: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        sample_mem[sample_count] <= $signed(s_axis_tdata);
                        if (s_axis_tlast) begin
                            frame_final <= (sample_count < 9'd256);
                            flush_after_frame <= (sample_count >= 9'd256);
                        end
                        if ((sample_count == 9'd511) || s_axis_tlast) begin
                            if (sample_count == 9'd511) begin
                                load_count <= '0;
                                output_count <= '0;
                                state <= LOAD_FFT;
                            end else begin
                                sample_count <= sample_count + 1'b1;
                                state <= PAD_FIRST;
                            end
                        end else
                            sample_count <= sample_count + 1'b1;
                    end
                end
                PAD_FIRST: begin
                    sample_mem[sample_count] <= '0;
                    if (sample_count == 9'd511) begin
                        load_count <= '0;
                        output_count <= '0;
                        state <= LOAD_FFT;
                    end else
                        sample_count <= sample_count + 1'b1;
                end
                COLLECT_HOP: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        sample_mem[9'd256 + sample_count[7:0]] <=
                            $signed(s_axis_tdata);
                        if (s_axis_tlast) begin
                            frame_final <= 1'b0;
                            flush_after_frame <= 1'b1;
                        end
                        if ((sample_count == 9'd255) || s_axis_tlast) begin
                            if (sample_count == 9'd255) begin
                                load_count <= '0;
                                output_count <= '0;
                                state <= LOAD_FFT;
                            end else begin
                                sample_count <= sample_count + 1'b1;
                                state <= PAD_HOP;
                            end
                        end else
                            sample_count <= sample_count + 1'b1;
                    end
                end
                PAD_HOP: begin
                    sample_mem[9'd256 + sample_count[7:0]] <= '0;
                    if (sample_count == 9'd255) begin
                        load_count <= '0;
                        output_count <= '0;
                        state <= LOAD_FFT;
                    end else
                        sample_count <= sample_count + 1'b1;
                end
                LOAD_FFT: begin
                    if (fft_s_valid && fft_s_ready) begin
                        if (load_count == 9'd511) begin
                            load_count <= '0;
                            output_count <= '0;
                            state <= OUTPUT_FFT;
                        end else
                            load_count <= load_count + 1'b1;
                    end
                end
                OUTPUT_FFT: begin
                    if (fft_m_valid && fft_m_ready) begin
                        if (output_count == 9'd511) begin
                            output_count <= '0;
                            sample_count <= '0;
                            if (flush_after_frame) begin
                                for (integer index = 0; index < 256; index = index + 1) begin
                                    sample_mem[index] <= sample_mem[index + 256];
                                    sample_mem[index + 256] <= '0;
                                end
                                frame_final <= 1'b1;
                                flush_after_frame <= 1'b0;
                                load_count <= '0;
                                state <= LOAD_FFT;
                            end else if (frame_final) begin
                                frame_final <= 1'b0;
                                state <= COLLECT_FIRST;
                            end else begin
                                for (integer index = 0; index < 256; index = index + 1)
                                    sample_mem[index] <= sample_mem[index + 256];
                                state <= COLLECT_HOP;
                            end
                        end else
                            output_count <= output_count + 1'b1;
                    end
                end
                default: state <= COLLECT_FIRST;
            endcase
        end
    end
endmodule
