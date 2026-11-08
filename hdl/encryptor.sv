`default_nettype none

// NOTE: This is a single stage pipeline!
module encrypt_siggen #(
    NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,
    input wire en,

    input wire up_valid,

    output logic [95:0] nonce,
    output logic [31:0] counter,
    output logic out_valid
);
  // This keeps incrementing up no matter what happens.
  // We capture its value when a new row of blocks starts.
  logic [95:0] generated_nonce;
  nonce_gen hello (
      .clk  (clk),
      .rst  (rst),
      .nonce(generated_nonce)
  );

  // block_count is the index of the block currently on the input.
  logic [31:0] block_count;
  evt_counter_32 #(
      .MAX_COUNT(NUM_F_BLOCKS)
  ) cntr (
      .clk  (clk),
      .rst  (rst),
      .evt  (up_valid && en),
      .count(block_count)
  );
  always_ff @(posedge clk) begin
    if (rst) begin
      nonce <= 96'h1;
      counter <= '0;
      out_valid <= 1'b0;
    end else if (en) begin
      out_valid <= up_valid;
      // Everything NEEDS to be delayed once.
      counter <= block_count;
      // First block of a row. We need a new nonce.
      if (up_valid && block_count == 0) nonce <= generated_nonce;
    end
  end
endmodule


module encryptor
  import constants::*;
#(
    NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,

    input wire [127:0] up_data,
    input wire up_tlast,

    input wire [127:0] secret, // TODO: make sure you load this in with brams!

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

  logic gen_valid;
  logic [95:0] gen_nonce;
  logic [31:0] gen_counter;
  logic gen_tlast;
  logic [127:0] gen_data_in;

  logic en;
  assign en = !valid | down_ready;
  // It is fine to depend on downstream ready because that is one way.
  assign ready = en;

  encrypt_siggen #(
      .NUM_F_BLOCKS(NUM_F_BLOCKS)
  ) generator (
      .clk(clk),
      .rst(rst),
      .en (en),

      .up_valid(up_valid),
      .nonce(gen_nonce),
      .counter(gen_counter),
      .out_valid(gen_valid)
  );

  // This works because the siggen module has delay 1 too!
  delay #(
      .DELAY(1),
      .WIDTH(128 + 1)
  ) pipeline_data_from_sig_into_aes (
      .clk(clk),
      .din ({up_data, up_tlast}),
      .en(en),
      .dout({gen_data_in, gen_tlast})
  );

  logic [127:0] aes_fin;
  logic aes_fin_valid;
  logic aes_tlast;
  logic [95:0] aes_nonce;
  logic [31:0] aes_counter;
  aes encrypt (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(gen_valid),
      .data_in(gen_data_in),
      .nonce(gen_nonce),
      .counter(gen_counter),
      .secret(secret),
      .encrypted_out(aes_fin),
      .encrypted_out_valid(aes_fin_valid)
  );
  delay #(
      .DELAY(AES_DELAY),
      .WIDTH(96 + 32 + 1)
  ) pipeline_aes_sync (
      .clk(clk),
      .en(en),
      .din ({gen_nonce, gen_counter, gen_tlast}),
      .dout({aes_nonce, aes_counter, aes_tlast})
  );
  /*
  * You MUST have all of the following at the end of the pipeline.
    output logic ready, // covered combinationally
    output logic valid,
    output logic [127:0] fin,
    output logic [127:0] ghash,
    output logic [95:0] nonce,
    output logic [31:0] counter,
    output logic tlast
  */

  // I *think* you have to do this, because the nonce can't arrive
  // before the data stream like it is in decryption.
  logic [127:0] nonce_hash_next;
  logic [127:0] nonce_hash;
  multiply nonce_mul (
      .X  ({gen_nonce, 32'b0}),
      .Y  (secret),
      .out(nonce_hash_next)
  );
  delay #(
      .DELAY(AES_DELAY),
      .WIDTH(128)
  ) pipeline_nonce_hash (
      .clk(clk),
      .en(en),
      .din (nonce_hash_next),
      .dout(nonce_hash)
  );

  ghasher hash (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(aes_fin_valid),
      .data_in(aes_fin),
      .restart(aes_counter == 0),
      .seed(nonce_hash),
      .secret(secret),
      .data_out(ghash), // this is the end of the pipeline!
      .data_out_valid(valid) // same here.
  );
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(128 + 96 + 32 + 1)
  ) pipeline_ghash_sync (
      .clk(clk),
      .en(en),
      .din ({aes_fin, aes_nonce, aes_counter, aes_tlast}),
      .dout({fin, nonce, counter, tlast})
  );

  // TODO: sconnect up siggten, the aes algorithm, and the ghash
  // Juni: Do we even need this?
  always_ff @(posedge clk) begin
    if (rst) begin
      // reset
    end else if (en) begin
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
    input wire [ 95:0] up_nonce,
    input wire [ 31:0] up_counter,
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
  typedef enum {
    IDLE,
    SEND_F0,
    SEND_G
  } serializer_state;
  serializer_state state;

  logic [127:0] buffer;
  logic self_ready;

  always_ff @(posedge clk) begin
    if (rst) begin
      is_hash <= 1'b0;
      state <= IDLE;
      data <= '0;
      self_ready <= 1'b1;
      valid <= 1'b0;
      buffer <= '0;
    end else if (!valid | down_ready) begin
      is_hash <= 1'b0;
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
            valid <= 1'b0;  // nothing to send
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

  assign ready = self_ready & (!valid | down_ready);

endmodule
`default_nettype wire
