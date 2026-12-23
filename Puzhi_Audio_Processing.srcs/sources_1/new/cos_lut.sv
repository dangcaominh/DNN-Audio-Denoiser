module cos_lut #(
    parameter int N = 4096 
)(
    input logic clk,
    input logic areset_n,
    input logic enable,
    input logic [15:0] u2,
    
    output logic signed [15:0] cos,
    output logic valid
);
    localparam int ADDR_W = $clog2(N);
    logic [15:0] rom [0:N - 1];
    
    initial begin
        $readmemh("cos_lut.mem", rom);
    end
    
    always_ff @(posedge clk) begin
        if (enable)
            cos <= $signed(rom[u2[15 -: ADDR_W]]);
    end
    
    always_ff @(posedge clk or negedge areset_n) begin
        if (!areset_n)
            valid <= 1'b0;
        else
            valid <= enable;
    end
endmodule