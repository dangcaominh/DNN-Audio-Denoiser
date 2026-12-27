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
    typedef enum logic [2:0] {
        LOAD_FRAME, CALCULATE_READ, CALCULATE_WRITE,
        PRIME_OUTPUT, SEND_FRAME
    } state_t;
    state_t state;

    logic [31:0] port_a_data;
    logic [31:0] port_b_data;
    logic        port_a_enable;
    logic        port_a_write;
    logic [8:0]  port_a_address;
    logic [31:0] port_a_write_data;
    logic        port_b_enable;
    logic        port_b_write;
    logic [8:0]  port_b_address;
    logic [31:0] port_b_write_data;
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
    logic [8:0] next_output_count;

    initial
        $readmemh(TWIDDLE_FILE, twiddle_mem);

    xpm_memory_tdpram #(
        .MEMORY_SIZE        (16384),
        .MEMORY_PRIMITIVE   ("block"),
        .CLOCKING_MODE      ("common_clock"),
        .MEMORY_INIT_FILE   ("none"),
        .USE_MEM_INIT       (0),
        .WRITE_DATA_WIDTH_A (32),
        .READ_DATA_WIDTH_A  (32),
        .BYTE_WRITE_WIDTH_A (32),
        .ADDR_WIDTH_A       (9),
        .READ_LATENCY_A     (1),
        .WRITE_MODE_A       ("read_first"),
        .WRITE_DATA_WIDTH_B (32),
        .READ_DATA_WIDTH_B  (32),
        .BYTE_WRITE_WIDTH_B (32),
        .ADDR_WIDTH_B       (9),
        .READ_LATENCY_B     (1),
        .WRITE_MODE_B       ("read_first")
    ) u_fft_data_mem (
        .sleep          (1'b0),
        .clka           (clk),
        .rsta           (1'b0),
        .ena            (port_a_enable),
        .regcea         (1'b1),
        .wea            (port_a_write),
        .addra          (port_a_address),
        .dina           (port_a_write_data),
        .injectsbiterra (1'b0),
        .injectdbiterra (1'b0),
        .douta          (port_a_data),
        .sbiterra       (),
        .dbiterra       (),
        .clkb           (clk),
        .rstb           (1'b0),
        .enb            (port_b_enable),
        .regceb         (1'b1),
        .web            (port_b_write),
        .addrb          (port_b_address),
        .dinb           (port_b_write_data),
        .injectsbiterrb (1'b0),
        .injectdbiterrb (1'b0),
        .doutb          (port_b_data),
        .sbiterrb       (),
        .dbiterrb       ()
    );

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

        product_rr = $signed(port_b_data[15:0]) * twiddle_real;
        product_ii = $signed(port_b_data[31:16]) * twiddle_imag;
        product_ri = $signed(port_b_data[15:0]) * twiddle_imag;
        product_ir = $signed(port_b_data[31:16]) * twiddle_real;
        rotated_real = {{1{product_rr[31]}}, product_rr} -
                       {{1{product_ii[31]}}, product_ii};
        rotated_imag = {{1{product_ri[31]}}, product_ri} +
                       {{1{product_ir[31]}}, product_ir};
        rotated_real = rotated_real >>> 15;
        rotated_imag = rotated_imag >>> 15;
        if (twiddle_index == 0) begin
            rotated_real = $signed(port_b_data[15:0]);
            rotated_imag = $signed(port_b_data[31:16]);
        end

        sum_real = $signed(port_a_data[15:0]) + rotated_real;
        sum_imag = $signed(port_a_data[31:16]) + rotated_imag;
        diff_real = $signed(port_a_data[15:0]) - rotated_real;
        diff_imag = $signed(port_a_data[31:16]) - rotated_imag;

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

        next_output_count = output_count + 9'd1;
        if (output_count == 9'd511)
            next_output_count = 9'd0;

        port_a_enable = 1'b0;
        port_a_write = 1'b0;
        port_a_address = '0;
        port_a_write_data = '0;
        port_b_enable = 1'b0;
        port_b_write = 1'b0;
        port_b_address = '0;
        port_b_write_data = '0;

        case (state)
            LOAD_FRAME: begin
                port_a_enable = s_axis_tvalid;
                port_a_write = s_axis_tvalid;
                port_a_address = bit_reversed_address;
                port_a_write_data = s_axis_tdata;
            end
            CALCULATE_READ: begin
                port_a_enable = 1'b1;
                port_a_address = address_a[8:0];
                port_b_enable = 1'b1;
                port_b_address = address_b[8:0];
            end
            CALCULATE_WRITE: begin
                port_a_enable = 1'b1;
                port_a_write = 1'b1;
                port_a_address = address_a[8:0];
                port_a_write_data = {next_a_imag[15:0], next_a_real[15:0]};
                port_b_enable = 1'b1;
                port_b_write = 1'b1;
                port_b_address = address_b[8:0];
                port_b_write_data = {next_b_imag[15:0], next_b_real[15:0]};
            end
            PRIME_OUTPUT: begin
                port_a_enable = 1'b1;
            end
            SEND_FRAME: begin
                port_a_enable = m_axis_tready;
                port_a_address = next_output_count;
            end
            default: begin
                port_a_enable = 1'b0;
                port_b_enable = 1'b0;
            end
        endcase

        s_axis_tready = (state == LOAD_FRAME);
        m_axis_tvalid = (state == SEND_FRAME);
        m_axis_tdata = port_a_data;
        m_axis_tlast = m_axis_tvalid && frame_last &&
                       (output_count == 9'd511);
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
                        if (s_axis_tlast)
                            frame_last <= 1'b1;
                        if (input_count == 9'd511) begin
                            frame_last <= frame_last | s_axis_tlast;
                            input_count <= '0;
                            butterfly_count <= '0;
                            stage <= '0;
                            state <= CALCULATE_READ;
                        end else
                            input_count <= input_count + 1'b1;
                    end
                end
                CALCULATE_READ:
                    state <= CALCULATE_WRITE;
                CALCULATE_WRITE: begin
                    if (butterfly_count == 9'd255) begin
                        butterfly_count <= '0;
                        if (stage == 4'd8)
                            state <= PRIME_OUTPUT;
                        else begin
                            stage <= stage + 1'b1;
                            state <= CALCULATE_READ;
                        end
                    end else begin
                        butterfly_count <= butterfly_count + 1'b1;
                        state <= CALCULATE_READ;
                    end
                end
                PRIME_OUTPUT: begin
                    output_count <= '0;
                    state <= SEND_FRAME;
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
