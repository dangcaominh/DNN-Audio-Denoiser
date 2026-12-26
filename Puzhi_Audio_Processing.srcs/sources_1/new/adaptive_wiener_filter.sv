`timescale 1ns / 1ps

module adaptive_wiener_filter #(
    parameter int FRAME_SAMPLES = 64,
    parameter int NOISE_GROUP_FRAMES = 16
) (
    input  logic                    clk,
    input  logic                    aresetn,
    input  logic                    sample_valid,
    input  logic signed [15:0]      noisy_sample,
    output logic signed [15:0]      denoised_sample
);
    localparam int SAMPLE_COUNT_W = $clog2(FRAME_SAMPLES);
    localparam int GROUP_COUNT_W = $clog2(NOISE_GROUP_FRAMES);

    logic [37:0] frame_energy_sum;
    logic [SAMPLE_COUNT_W-1:0] sample_count;
    logic [GROUP_COUNT_W-1:0] group_count;
    logic [31:0] noise_group_min;
    logic [31:0] noise_power;
    logic [15:0] alpha_q15;

    logic signed [31:0] sample_extended;
    logic [31:0] sample_power;
    logic [37:0] completed_frame_sum;
    logic [31:0] completed_frame_power;
    logic [31:0] power_estimate;
    logic [31:0] sample_power_estimate_next;
    logic frame_valid;
    logic [31:0] group_candidate;
    logic [47:0] adjusted_noise_product;
    logic [31:0] adjusted_noise_power;
    logic [31:0] estimated_signal_power;
    logic [15:0] gain_q15;
    logic signed [32:0] sample_multiply_input;
    logic signed [32:0] gain_multiply_input;
    logic signed [32:0] scaled_sample;
    logic signed [32:0] rounded_sample;
    logic signed [32:0] scaled_sample_q15;

    always_comb begin
        sample_extended = {{16{noisy_sample[15]}}, noisy_sample};
        sample_power = sample_extended * sample_extended;
        sample_multiply_input = {{17{noisy_sample[15]}}, noisy_sample};
        gain_multiply_input = $signed({16'd0, gain_q15});
        completed_frame_sum = frame_energy_sum + {6'd0, sample_power};
        completed_frame_power = completed_frame_sum >> SAMPLE_COUNT_W;
        frame_valid = sample_valid &&
                      (sample_count == FRAME_SAMPLES - 1);
        sample_power_estimate_next = power_estimate -
                                     (power_estimate >> 4) +
                                     (sample_power >> 4);
        group_candidate = (frame_valid && (group_count == 0)) ?
                          completed_frame_power :
                          ((completed_frame_power < noise_group_min) ?
                           completed_frame_power : noise_group_min);

        adjusted_noise_product = noise_power * alpha_q15;
        adjusted_noise_power = adjusted_noise_product >> 15;
        estimated_signal_power =
            (power_estimate > adjusted_noise_power) ?
            power_estimate - adjusted_noise_power : 32'd0;

        scaled_sample = sample_multiply_input * gain_multiply_input;
        rounded_sample = scaled_sample + 33'sd16384;
        scaled_sample_q15 = rounded_sample >>> 15;
        if (scaled_sample_q15 > 33'sd32767)
            denoised_sample = 16'sh7FFF;
        else if (scaled_sample_q15 < -33'sd32768)
            denoised_sample = 16'sh8000;
        else
            denoised_sample = scaled_sample_q15[15:0];
    end

    q15_ratio u_wiener_gain (
            .numerator   (estimated_signal_power),
            .denominator (power_estimate),
            .ratio_q15   (gain_q15)
    );

    dnn_wiener_parameter u_dnn_wiener_parameter (
        .clk         (clk),
        .aresetn     (aresetn),
        .frame_valid (frame_valid),
        .frame_power (completed_frame_power),
        .noise_power (noise_power),
        .alpha_q15   (alpha_q15)
    );

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            frame_energy_sum <= '0;
            sample_count <= '0;
            group_count <= '0;
            noise_group_min <= 32'hFFFF_FFFF;
            noise_power <= 32'd1;
            power_estimate <= 32'd1;
        end else if (sample_valid) begin
            power_estimate <= sample_power_estimate_next;
            if (frame_valid) begin
                frame_energy_sum <= '0;
                sample_count <= '0;

                if (group_count == NOISE_GROUP_FRAMES - 1) begin
                    group_count <= '0;
                    noise_group_min <= 32'hFFFF_FFFF;
                    if (group_candidate >= noise_power)
                        noise_power <= noise_power +
                                       ((group_candidate - noise_power) >> 4);
                    else
                        noise_power <= noise_power -
                                       ((noise_power - group_candidate) >> 4);
                end else begin
                    group_count <= group_count + 1'b1;
                    noise_group_min <= group_candidate;
                end
            end else begin
                frame_energy_sum <= completed_frame_sum;
                sample_count <= sample_count + 1'b1;
            end
        end
    end

    initial begin
        if (FRAME_SAMPLES < 2 || (FRAME_SAMPLES & (FRAME_SAMPLES - 1)) != 0)
            $error("FRAME_SAMPLES must be a power of two greater than one");
        if (NOISE_GROUP_FRAMES < 2 ||
            (NOISE_GROUP_FRAMES & (NOISE_GROUP_FRAMES - 1)) != 0)
            $error("NOISE_GROUP_FRAMES must be a power of two greater than one");
    end
endmodule
