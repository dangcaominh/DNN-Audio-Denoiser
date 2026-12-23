module lfsr32 #(
    parameter logic [31:0] SEED = 32'hACE1_1234
)(
    input logic clk,
    input logic areset_n,
    
    output logic [31:0] random_out
);
    
    function automatic logic [31:0] leap32(
        input logic [31:0] s
    );
        logic [31:0] state;
        logic feedback;
        state = s;
        for(int i = 0; i < 32; i = i + 1) begin
            feedback = state[31] ^ state[21] ^ state[1] ^ state[0];
            state = {state[30:0], feedback};
        end
        return state;
    endfunction
   
    
    always_ff @(posedge clk or negedge areset_n) begin
        if(!areset_n) begin
            random_out <= SEED;
        end else begin
            random_out <= leap32(random_out);
        end
    end
    
    initial begin
        if(SEED == 32'd0)
            $error("Seed cannot be zero");
    end

endmodule