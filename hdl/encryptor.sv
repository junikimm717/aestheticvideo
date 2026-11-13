`default_nettype none

// NOTE: This is a single stage pipeline!
module encrypt_siggen
  import constants::*;
#(
    NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,
    input wire en,

    input wire up_valid,

    output logic [95:0] nonce,
    output logic [31:0] counter,
    output logic out_valid,

    // Each row spends one cycle sending its mask block through AES.
    output logic inserting_mask,  // combinational: this cycle is the mask's slot
    output logic is_mask  // delayed once, like counter and nonce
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
  logic mask_sent;
  assign inserting_mask = up_valid && block_count == 0 && !mask_sent;

  evt_counter_32 #(
      .MAX_COUNT(NUM_F_BLOCKS)
  ) cntr (
      .clk  (clk),
      .rst  (rst),
      .evt  (up_valid && en && !inserting_mask),
      .count(block_count)
  );
  always_ff @(posedge clk) begin
    if (rst) begin
      nonce <= 96'h1;
      counter <= '0;
      out_valid <= 1'b0;
      is_mask <= 1'b0;
      mask_sent <= 1'b0;
    end else if (en) begin
      out_valid <= up_valid;
      is_mask <= inserting_mask;
      // Everything NEEDS to be delayed once.
      counter <= inserting_mask ? TAG_MASK_COUNTER : block_count;
      if (inserting_mask) begin
        // Start of a row. We need a new nonce, and the mask block goes first.
        nonce <= generated_nonce;
        mask_sent <= 1'b1;
      end else if (up_valid && block_count == NUM_F_BLOCKS - 1) begin
        mask_sent <= 1'b0;
      end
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
    input wire [127:0] hash_secret, // TODO: This is AES(K, 0); we have the software infrastructure to gen this.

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
  logic inserting_mask;
  logic gen_is_mask;

  logic en;
  assign en = !valid | down_ready;
  // It is fine to depend on downstream ready because that is one way.
  // BUT when we are trying to compute tags, we need to leave some space in the pipeline.
  assign ready = en && !inserting_mask;

  encrypt_siggen #(
      .NUM_F_BLOCKS(NUM_F_BLOCKS)
  ) generator (
      .clk(clk),
      .rst(rst),
      .en (en),

      .up_valid(up_valid),
      .nonce(gen_nonce),
      .counter(gen_counter),
      .out_valid(gen_valid),
      .inserting_mask(inserting_mask),
      .is_mask(gen_is_mask)
  );

  // This works because the siggen module has delay 1 too!
  delay #(
      .DELAY(1),
      .WIDTH(128 + 1)
  ) pipeline_data_from_sig_into_aes (
      .clk(clk),
      // The final stage is an xor
      // When calculating a mask, we want raw AES(K, {nonce, 0xFFFFFFFF})
      // So passing a zero gives us that.
      .din ({inserting_mask ? 128'b0 : up_data, up_tlast}),
      .en(en),
      .dout({gen_data_in, gen_tlast})
  );

  logic [127:0] aes_fin;
  logic aes_fin_valid;
  logic aes_tlast;
  logic [95:0] aes_nonce;
  logic [31:0] aes_counter;
  logic aes_is_mask;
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
      .WIDTH(96 + 32 + 1 + 1)
  ) pipeline_aes_sync (
      .clk(clk),
      .en(en),
      .din ({gen_nonce, gen_counter, gen_tlast, gen_is_mask}),
      .dout({aes_nonce, aes_counter, aes_tlast, aes_is_mask})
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

  // When the pipeline stage is dealing with a mask, it can now do double duty
  // By also calculating the Ghash of the first block.
  logic [127:0] raw_ghash;
  logic ghash_valid;
  logic out_is_mask;
  ghasher hash (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(aes_fin_valid),
      .data_in(aes_is_mask ? {aes_nonce, 32'b0} : aes_fin),
      .restart(aes_is_mask),
      .seed(128'b0),
      .secret(hash_secret),
      .data_out(raw_ghash),
      .data_out_valid(ghash_valid)
  );
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(128 + 96 + 32 + 1 + 1)
  ) pipeline_ghash_sync (
      .clk(clk),
      .en(en),
      .din ({aes_fin, aes_nonce, aes_counter, aes_tlast, aes_is_mask}),
      .dout({fin, nonce, counter, tlast, out_is_mask})
  );

  logic [127:0] tag_mask;
  always_ff @(posedge clk) begin
    if (rst) begin
      tag_mask <= '0;
    end else if (en && aes_fin_valid && aes_is_mask) begin
      // This ONLY works because ghash is a single stage pipeline.
      tag_mask <= aes_fin;
    end
  end

  // You MUST do the XOR here so the attacker can't just extract your secret.
  assign ghash = raw_ghash ^ tag_mask;
  assign valid = ghash_valid && !out_is_mask;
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
    input wire up_tlast,

    // EVERY MODULE NEEDS THESE FOUR WIRES!!!
    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [127:0] data,
    output logic is_hash,
    output logic tlast
);
  typedef enum {
    IDLE,
    SEND_F0,
    SEND_G
  } serializer_state;
  serializer_state state;

  logic [127:0] buffer;
  logic buffer_tlast;
  logic self_ready;
  logic en;
  assign en = !valid | down_ready;

  logic en;
  assign en = !valid | down_ready;

  always_ff @(posedge clk) begin
    if (rst) begin
      is_hash <= 1'b0;
      tlast <= 1'b0;
      state <= IDLE;
      data <= '0;
      self_ready <= 1'b1;
      valid <= 1'b0;
      buffer <= '0;
      buffer_tlast <= 1'b0;
    end else if (en) begin
      is_hash <= 1'b0;
      tlast <= 1'b0;
      case (state)
        IDLE: begin
          if (up_valid) begin
            valid <= 1'b1;
            if (up_counter == '0) begin
              state <= SEND_F0;
              self_ready <= 1'b0;
              buffer <= up_fin;
              buffer_tlast <= up_tlast;

              data <= {up_nonce, 32'b0};
            end else if (up_counter == (NUM_F_BLOCKS - 1)) begin
              state <= SEND_G;
              self_ready <= 1'b0;
              buffer <= up_ghash;

              data <= up_fin;
              tlast <= up_tlast;
            end else begin
              state <= IDLE;
              self_ready <= 1'b1;

              data <= up_fin;
              tlast <= up_tlast;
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
          tlast <= buffer_tlast;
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

  assign ready = self_ready & en;

endmodule
`default_nettype wire
