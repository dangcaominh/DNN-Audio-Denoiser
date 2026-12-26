`timescale 1ns / 1ps

module fft512_axis #(
    parameter INVERSE = 0,
    parameter TWIDDLE_FILE = "fft512_twiddle.mem"
) (
    input  logic        clk,
    input  logic        aresetn,
    input  logic [31:0] s_axis_tdata,
    input  logic        s_axis_tvalid,
    input  logic        s_axis_tlast,
    output logic        s_axis_tready,
    output logic [31:0] m_axis_tdata,
    output logic        m_axis_tvalid,
    output logic        m_axis_tlast,
    input  logic        m_axis_tready
);
    typedef enum logic [1:0] {LOAD_FRAME, CALCULATE, SEND_FRAME} state_t;
    state_t state;

    logic signed [15:0] real_mem [0:511];
    logic signed [15:0] imag_mem [0:511];
    logic [31:0] twiddle_mem [0:255];
    logic [8:0] input_count;
    logic [8:0] butterfly_count;
    logic [8:0] output_count;
    logic [3:0] stage;
    logic frame_last;

    integer group_index;
    integer offset;
    integer span_half;
    integer address_a;
    integer address_b;
    integer twiddle_index;
    integer bit_index;
    logic [8:0] bit_reversed_address;
    logic signed [15:0] twiddle_real;
    logic signed [15:0] twiddle_imag;
    logic signed [31:0] product_rr;
    logic signed [31:0] product_ii;
    logic signed [31:0] product_ri;
    logic signed [31:0] product_ir;
    logic signed [32:0] rotated_real;
    logic signed [32:0] rotated_imag;
    logic signed [32:0] sum_real;
    logic signed [32:0] sum_imag;
    logic signed [32:0] diff_real;
    logic signed [32:0] diff_imag;
    logic signed [32:0] next_a_real;
    logic signed [32:0] next_a_imag;
    logic signed [32:0] next_b_real;
    logic signed [32:0] next_b_imag;

    initial
        $readmemh(TWIDDLE_FILE, twiddle_mem);

    always_comb begin
        bit_reversed_address = '0;
        for (bit_index = 0; bit_index < 9; bit_index = bit_index + 1)
            bit_reversed_address[bit_index] = input_count[8-bit_index];

        span_half = 1 << stage;
        group_index = butterfly_count >> stage;
        offset = butterfly_count & (span_half - 1);
        address_a = group_index * (span_half * 2) + offset;
        address_b = address_a + span_half;
        twiddle_index = offset << (8-stage);

        twiddle_real = $signed(twiddle_mem[twiddle_index][15:0]);
        if (INVERSE)
            twiddle_imag = -$signed(twiddle_mem[twiddle_index][31:16]);
        else
            twiddle_imag = $signed(twiddle_mem[twiddle_index][31:16]);

        product_rr = $signed(real_mem[address_b]) * twiddle_real;
        product_ii = $signed(imag_mem[address_b]) * twiddle_imag;
        product_ri = $signed(real_mem[address_b]) * twiddle_imag;
        product_ir = $signed(imag_mem[address_b]) * twiddle_real;
        rotated_real = {{1{product_rr[31]}}, product_rr} -
                       {{1{product_ii[31]}}, product_ii};
        rotated_imag = {{1{product_ri[31]}}, product_ri} +
                       {{1{product_ir[31]}}, product_ir};
        rotated_real = rotated_real >>> 15;
        rotated_imag = rotated_imag >>> 15;
        if (twiddle_index == 0) begin
            rotated_real = $signed(real_mem[address_b]);
            rotated_imag = $signed(imag_mem[address_b]);
        end

        sum_real = $signed(real_mem[address_a]) + rotated_real;
        sum_imag = $signed(imag_mem[address_a]) + rotated_imag;
        diff_real = $signed(real_mem[address_a]) - rotated_real;
        diff_imag = $signed(imag_mem[address_a]) - rotated_imag;

        if (INVERSE) begin
            next_a_real = sum_real;
            next_a_imag = sum_imag;
            next_b_real = diff_real;
            next_b_imag = diff_imag;
        end else begin
            next_a_real = sum_real >>> 1;
            next_a_imag = sum_imag >>> 1;
            next_b_real = diff_real >>> 1;
            next_b_imag = diff_imag >>> 1;
        end
    end

    always_comb begin
        s_axis_tready = (state == LOAD_FRAME);
        m_axis_tvalid = (state == SEND_FRAME);
        m_axis_tdata = {imag_mem[output_count], real_mem[output_count]};
        m_axis_tlast = m_axis_tvalid && frame_last && (output_count == 9'd511);
    end

    always_ff @(posedge clk or negedge aresetn) begin
        if (!aresetn) begin
            state <= LOAD_FRAME;
            input_count <= '0;
            butterfly_count <= '0;
            output_count <= '0;
            stage <= '0;
            frame_last <= 1'b0;
        end else begin
            case (state)
                LOAD_FRAME: begin
                    if (s_axis_tvalid && s_axis_tready) begin
                        real_mem[bit_reversed_address] <= $signed(s_axis_tdata[15:0]);
                        imag_mem[bit_reversed_address] <= $signed(s_axis_tdata[31:16]);
                        if (s_axis_tlast)
                            frame_last <= 1'b1;
                        if (input_count == 9'd511) begin
                            frame_last <= frame_last | s_axis_tlast;
                            input_count <= '0;
                            butterfly_count <= '0;
                            stage <= '0;
                            state <= CALCULATE;
                        end else
                            input_count <= input_count + 1'b1;
                    end
                end
                CALCULATE: begin
                    real_mem[address_a] <= next_a_real[15:0];
                    imag_mem[address_a] <= next_a_imag[15:0];
                    real_mem[address_b] <= next_b_real[15:0];
                    imag_mem[address_b] <= next_b_imag[15:0];
                    if (butterfly_count == 9'd255) begin
                        butterfly_count <= '0;
                        if (stage == 4'd8) begin
                            output_count <= '0;
                            state <= SEND_FRAME;
                        end else
                            stage <= stage + 1'b1;
                    end else
                        butterfly_count <= butterfly_count + 1'b1;
                end
                SEND_FRAME: begin
                    if (m_axis_tready) begin
                        if (output_count == 9'd511) begin
                            output_count <= '0;
                            frame_last <= 1'b0;
                            state <= LOAD_FRAME;
                        end else
                            output_count <= output_count + 1'b1;
                    end
                end
                default: state <= LOAD_FRAME;
            endcase
        end
    end
endmodule
