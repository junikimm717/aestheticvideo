`default_nettype none

module vt_encode #(
    DATA_WIDTH = 26,
    NUM_PARITY_BITS = 5
) (
    input wire clk,
    input wire rst,
    input wire [DATA_WIDTH-1:0] data_in,

    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [DATA_WIDTH+NUM_PARITY_BITS-1:0] data_out
);

    localparam int TOTAL_WIDTH = DATA_WIDTH + NUM_PARITY_BITS;

    logic [NUM_PARITY_BITS-1:0] sum;
    always_comb begin
        int cur;

        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;

        cur = 0;
        sum = 0;
        for (int i = 0; i < TOTAL_WIDTH; i++) begin
            if (((i+1)&i) != 0) begin // i+1 isn't a power of 2
                data_out[i] = data_in[cur];
                if (data_in[cur]) begin
                    sum = sum + (i+1);
                end
                cur = cur + 1;
            end
        end

        for (int i = 0; i < NUM_PARITY_BITS; i++) begin
            data_out[(1<<i)-1] = ~sum[i];
        end
    end

endmodule


module vt_decode #(
    DATA_WIDTH = 26,
    NUM_PARITY_BITS = 5
) (
    input wire clk,
    input wire rst,
    input wire [DATA_WIDTH+NUM_PARITY_BITS-1:0] data_in,

    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [DATA_WIDTH-1:0] data_out
);
    localparam int TOTAL_WIDTH = DATA_WIDTH + NUM_PARITY_BITS;

    logic [TOTAL_WIDTH-1:0] corrected_data_in;
    logic [NUM_PARITY_BITS-1:0] sum;
    logic [NUM_PARITY_BITS-1:0] diff;

    logic [NUM_PARITY_BITS-1:0] ones_before [TOTAL_WIDTH-1:0];
    logic [NUM_PARITY_BITS-1:0] zeroes_before [TOTAL_WIDTH-1:0];
    logic [NUM_PARITY_BITS-1:0] tot_ones;

    logic [NUM_PARITY_BITS-1:0] thresh;


    always_comb begin
        int pos;

        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;

        sum = 0;
        ones_before[0] = 0;
        zeroes_before[0] = 0;
        for (int i = 0; i < TOTAL_WIDTH-1; i++) begin
            ones_before[i+1] = ones_before[i] + data_in[i];
            zeroes_before[i+1] = zeroes_before[i] + !data_in[i];
            if (data_in[i] == 1) begin
                sum = sum + (i+1);
            end
        end
        diff = ~sum;
        corrected_data_in = 0;
        tot_ones = ones_before[TOTAL_WIDTH-1];
        if (diff <= tot_ones) begin
            // a 0 was deleted
            thresh = tot_ones - diff;
            for (int i = 0; i < TOTAL_WIDTH; i++) begin
                if (ones_before[i] > thresh) begin
                    corrected_data_in[i] = data_in[i-1];
                end else if (ones_before[i] == thresh && (i == TOTAL_WIDTH-1 || data_in[i] == 1)) begin
                    corrected_data_in[i] = 0;
                end else begin
                    corrected_data_in[i] = data_in[i];
                end
            end
        end else begin
            // a 1 was deleted
            thresh = diff - tot_ones - 1'b1;
            for (int i = 0; i < TOTAL_WIDTH; i++) begin
                if (zeroes_before[i] > thresh) begin
                    corrected_data_in[i] = data_in[i-1];
                end else if (zeroes_before[i] == thresh && (i == TOTAL_WIDTH-1 || data_in[i] == 0)) begin
                    corrected_data_in[i] = 1;
                end else begin
                    corrected_data_in[i] = data_in[i];
                end
            end
        end
        pos = 0;
        for (int i = 0; i < TOTAL_WIDTH; i++) begin
            if (((i+1)&i) != 0) begin // i isn't a power of two
                data_out[pos] = corrected_data_in[i];
                pos = pos + 1;
            end
        end
    end
endmodule

// resistant to deletion of any BLOCK_SIZE consecutive elements
module vt_block_encode #(
    NUM_BLOCKS = 26,
    BLOCK_SIZE = 5,
    NUM_PARITY_BITS = 5
) (
    input wire clk,
    input wire rst,
    input wire [NUM_BLOCKS*BLOCK_SIZE-1:0] data_in,

    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [(NUM_BLOCKS+NUM_PARITY_BITS)*BLOCK_SIZE-1:0] data_out
);

    logic [NUM_BLOCKS-1:0] strides [BLOCK_SIZE-1:0]; // unit to encode
    logic [NUM_BLOCKS+NUM_PARITY_BITS-1:0] strides_out [BLOCK_SIZE-1:0];
    always_comb begin
        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;
        for (int i = 0; i < BLOCK_SIZE; i++) begin
            for (int j = 0; j < NUM_BLOCKS; j++) begin
                strides[i][j] = data_in[i + j * BLOCK_SIZE];
            end
        end
    end

    genvar g;
    for (g = 0; g < BLOCK_SIZE; g++) begin
        vt_encode #(
            .DATA_WIDTH(NUM_BLOCKS),
            .NUM_PARITY_BITS(NUM_PARITY_BITS)
        ) encoder (
            .clk(clk),
            .rst(rst),
            .data_in(strides[g]),
            .up_valid(up_valid),
            .down_ready(down_ready),
            .ready(),
            .valid(),
            .data_out(strides_out[g])
        );
    end

    always_comb begin
        for (int i = 0; i < BLOCK_SIZE; i++) begin
            for (int j = 0; j < NUM_BLOCKS+NUM_PARITY_BITS; j++) begin
                data_out[i + j * BLOCK_SIZE] = strides_out[i][j];
            end
        end
    end

endmodule

module vt_block_decode #(
    NUM_BLOCKS = 26,
    BLOCK_SIZE = 5,
    NUM_PARITY_BITS = 5
) (
    input wire clk,
    input wire rst,
    input wire [(NUM_BLOCKS+NUM_PARITY_BITS)*BLOCK_SIZE-1:0] data_in,

    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [NUM_BLOCKS*BLOCK_SIZE-1:0] data_out
);

    logic [NUM_BLOCKS+NUM_PARITY_BITS-1:0] strides [BLOCK_SIZE-1:0]; // unit to decode
    logic [NUM_BLOCKS-1:0] strides_out [BLOCK_SIZE-1:0];
    always_comb begin
        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;
        for (int i = 0; i < BLOCK_SIZE; i++) begin
            for (int j = 0; j < NUM_BLOCKS+NUM_PARITY_BITS; j++) begin
                strides[i][j] = data_in[i + j * BLOCK_SIZE];
            end
        end
    end

    genvar g;
    for (g = 0; g < BLOCK_SIZE; g++) begin
        vt_decode #(
            .DATA_WIDTH(NUM_BLOCKS),
            .NUM_PARITY_BITS(NUM_PARITY_BITS)
        ) encoder (
            .clk(clk),
            .rst(rst),
            .data_in(strides[g]),
            .up_valid(up_valid),
            .down_ready(down_ready),
            .ready(),
            .valid(),
            .data_out(strides_out[g])
        );
    end

    always_comb begin
        for (int i = 0; i < BLOCK_SIZE; i++) begin
            for (int j = 0; j < NUM_BLOCKS + NUM_PARITY_BITS; j++) begin
                data_out[i + j * BLOCK_SIZE] = strides_out[i][j];
            end
        end
    end
endmodule



`default_nettype wire