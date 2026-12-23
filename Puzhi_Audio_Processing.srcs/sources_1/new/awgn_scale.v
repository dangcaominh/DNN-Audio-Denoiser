`timescale 1ns / 1ps

module awgn_scale (
    input  wire                clk,
    input  wire                areset_n,
    input  wire                enable,
    input  wire        [15:0]  sigma,

    output wire signed [15:0]  noise_output,    // Q1.15
    output wire                ready
);
    wire [31:0] random_out;
    lfsr32 u_lfsr32 (
        .clk        (clk),
        .areset_n   (areset_n),
        .random_out (random_out)
    );

    wire [15:0] u1;
    wire [15:0] u2;

    assign {u1, u2} = random_out;

    wire signed [15:0] cos;
    wire               cos_ready;

    cos_lut u_cos_lut (
        .clk      (clk),
        .areset_n (areset_n),
        .enable   (enable),
        .u2       (u2),
        .cos      (cos),
        .valid    (cos_ready)
    );

    wire [15:0] radius;
    wire        radius_ready;

    radius_lut u_radius_lut (
        .clk      (clk),
        .areset_n (areset_n),
        .enable   (enable),
        .u1       (u1),
        .radius   (radius),
        .valid    (radius_ready)
    );

    reg  signed [32:0] z;
    wire signed [17:0] rounded;
    assign rounded = (z + 33'sd4096) >>> 13;

    reg  signed [34:0] g;
    always @(posedge clk) begin
        z <= cos * $signed({1'b0, radius});
        g <= rounded * $signed({1'b0, sigma});
    end

    wire signed [34:0] scaled;
    assign scaled = (g + 35'sd4096) >>> 13;

    assign noise_output = (scaled > 35'sd32767)  ? 16'sh7FFF :
                          (scaled < -35'sd32768) ? 16'sh8000 :
                                                   $signed(scaled[15:0]);

    reg v1, v2;
    always @(posedge clk or negedge areset_n) begin
        if (!areset_n) {v2, v1} <= 2'b00;
        else           {v2, v1} <= {v1, cos_ready && radius_ready};
    end

    assign ready = v2;

endmodule