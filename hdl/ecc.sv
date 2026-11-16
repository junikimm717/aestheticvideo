`default_nettype none

module hamming_encode #(
    DATA_WIDTH = 129,
    NUM_PARITY_BITS = 8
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

    always_comb begin
        int cur;
        int pos;

        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;

        cur = 0;
        for (int i = 0; i < TOTAL_WIDTH; i++) begin
            if (((i+1)&i) != 0) begin // i+1 isn't a power of 2
                data_out[i] = data_in[cur];
                cur = cur + 1;
            end
        end

        for (int i = 0; i < NUM_PARITY_BITS; i++) begin
            pos = (1<<i)-1;
            data_out[pos] = 0;
            for (int j = 0; j < TOTAL_WIDTH; j++) begin
                if (((j+1)&j)!=0 && (((j+1)>>i)&1) == 1) begin // j+1 isn't a power of 2 and ith bit of j+1 is 1
                    data_out[pos] = data_out[pos] ^ data_out[j];
                end
            end
        end
    end
endmodule

module hamming_decode #(
    DATA_WIDTH = 129,
    NUM_PARITY_BITS = 8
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

    logic parity;

    always_comb begin
        int err;
        int cur;

        ready = (!rst) && down_ready;
        valid = (!rst) && up_valid;

        err = 0;
        for (int i = 0; i < NUM_PARITY_BITS; i++) begin
            parity = 0;
            for (int j = 0; j < TOTAL_WIDTH; j++) begin
                if ((((j+1)>>i)&1) == 1) begin // ith bit of j+1 is 1
                    parity = parity ^ data_in[j];
                end
            end
            err = err ^ (parity << i);
        end

        cur = 0;
        for (int i = 0; i < TOTAL_WIDTH; i++) begin
            if (((i+1)&i) != 0) begin // i isn't a power of two
                if (i+1!=err) begin
                    data_out[cur] = data_in[i];
                end else begin
                    data_out[cur] = ~data_in[i];
                end
                cur = cur + 1;
            end
        end
    end
endmodule
`default_nettype wire