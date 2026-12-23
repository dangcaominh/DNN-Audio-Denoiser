module radius_lut(
    input logic clk,
    input logic areset_n,
    input logic enable,
    input logic [15:0] u1,
    
    output logic [15:0] radius,
    output logic valid
);

    logic [15:0] rom [0:65535];

    initial begin
        $readmemh("radius_lut.mem", rom);
    end
    
    always_ff @(posedge clk) begin
            if (enable)
                radius <= rom[u1];
        end
        
        always_ff @(posedge clk or negedge areset_n) begin
            if (!areset_n)
                valid <= 1'b0;
            else
                valid <= enable;
        end
endmodule