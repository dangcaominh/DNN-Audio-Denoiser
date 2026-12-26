`timescale 1ns / 1ps

module q15_ratio (
    input  logic [31:0] numerator,
    input  logic [31:0] denominator,
    output logic [15:0] ratio_q15
);
    logic [32:0] remainder;
    logic [32:0] denominator_extended;

    always_comb begin
        remainder = {1'b0, numerator};
        denominator_extended = {1'b0, denominator};
        ratio_q15 = 16'd0;

        if (denominator != 0) begin
            if (numerator >= denominator)
                ratio_q15 = 16'h8000;
            else begin
                for (int bit_index = 14; bit_index >= 0; bit_index--) begin
                    remainder = remainder << 1;
                    if (remainder >= denominator_extended) begin
                        remainder = remainder - denominator_extended;
                        ratio_q15[bit_index] = 1'b1;
                    end
                end
            end
        end
    end
endmodule
