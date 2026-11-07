`default_nettype none
module encrypt_siggen #(
  NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,
    input wire en,

    input wire down_ready,
    input wire up_valid,

    output logic [127:0] dout,
    output logic [ 95:0] nonce,
    output logic [ 31:0] counter
);

endmodule


module encryptor #(
  NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,

    input wire [127:0] up_data,
    input wire up_tlast,

    input wire [127:0] secret, // constant

    // EVERY MODULE NEEDS THESE FOUR WIRES!!!
    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [127:0] fin,
    output logic [127:0] ghash,
    output logic [95:0] nonce,
    output logic [31:0] counter,
    output logic tlast
);

  logic [127:0] gen_dout;
  logic [ 95:0] gen_nonce;
  logic [ 31:0] gen_counter;

  encrypt_siggen #(
    .NUM_F_BLOCKS(NUM_F_BLOCKS)
  ) generator (
    .clk(clk),
    .rst(rst),
    .up_valid(up_valid),
    .down_ready(down_ready),
    .dout(gen_dout),
    .nonce(gen_nonce),
    .counter(gen_counter)
  );

  // TODO: sconnect up siggten, the aes algorithm, and the ghash
  always_ff @(posedge clk) begin
    if (rst) begin
      // reset
    end else if (!valid | down_ready) begin
      // backpressure
    end
  end
endmodule

// this is another axi module that eats the signals from the encryptor.
module encryption_serializer #(
  NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,

    input wire [127:0] up_fin,
    input wire [127:0] up_ghash,
    input wire [95:0] up_nonce,
    input wire [31:0] up_counter,
    // TODO: what are we doing about the tlast logic?
    // input wire up_tlast,

    // EVERY MODULE NEEDS THESE FOUR WIRES!!!
    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [127:0] data,
    output logic is_hash
    // output logic tlast
);
  typedef enum {IDLE, SEND_F0, SEND_G} serializer_state;
  serializer_state state;

  logic [127:0] buffer;
  logic self_ready;

  always_ff @(posedge clk) begin
    is_hash <= 1'b0;
    if (rst) begin
      state <= IDLE;
      data <= '0;
      self_ready <= 1'b1;
      valid <= 1'b0;
      buffer <= '0;
    end else if (!valid | down_ready) begin
      case (state) 
        IDLE: begin 
          if (up_valid) begin 
            valid <= 1'b1;
            if (up_counter == '0) begin 
              state <= SEND_F0;
              self_ready <= 1'b0;
              buffer <= up_fin;

              data <= {up_nonce, 32'b0};
            end else if (up_counter == (NUM_F_BLOCKS - 1)) begin 
              state <= SEND_G;
              self_ready <= 1'b0;
              buffer <= up_ghash;

              data <= up_fin;
            end else begin 
              state <= IDLE;
              self_ready <= 1'b1;

              data <= up_fin;
            end
          end else begin 
            self_ready <= 1'b1;
            state <= IDLE;
            valid <= 1'b0; // nothing to send
          end
        end
        SEND_F0: begin 
          state <= IDLE;
          self_ready <= 1'b1;

          valid <= 1'b1;
          data <= buffer;
        end
        SEND_G: begin 
          state <= IDLE;
          self_ready <= 1'b1;

          valid <= 1'b1;
          data <= buffer;
          is_hash <= 1'b1;
        end
      endcase
    end
  end

  assign ready = self_ready & down_ready;

endmodule
`default_nettype wire
