`default_nettype none

// the entire decryptor is one axi module (unlike the encryptor!)
module decryptor
  import constants::*;
#(
    NUM_F_BLOCKS = 80
) (
    input wire clk,
    input wire rst,

    input wire [127:0] up_data,
    input wire up_is_hash,
    input wire up_tlast,

    input wire [127:0] secret,  // constant
    input wire [127:0] hash_secret,  // constant, this is AES(K, 0)

    // EVERY MODULE NEEDS THESE FOUR WIRES!!!
    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [127:0] data_out,
    output logic tlast,
    output logic out_is_G_block,
    output logic out_ghash_correct
);

  assign en = !valid | down_ready;
  // Unlike the encryptor, we get a free cycle when G is set to use to 
  // compute AES_K(J0) with!
  // this perfectly sets up the pipelining so AES_K(J0) is exactly ready 
  // when our ghash is
  assign ready = en;

  logic [127:0] intermediate_data;
  logic [ 95:0] current_nonce;
  logic [ 31:0] current_counter;
  logic         deserial_valid;

  decryptor_deserializer deserial (
      .clk(clk),
      .rst(rst),
      .en(en),
      .up_data(up_data),
      .up_is_hash(up_is_hash),
      .data_in_valid(up_valid),

      .data_out(intermediate_data),
      .nonce_out(current_nonce),
      .counter_out(current_counter),
      .data_out_valid(deserial_valid)
  );

  // combinationally assign helper valid wires
  logic is_G_block;
  logic is_F_block;
  logic is_nonce_only;
  assign is_G_block = (current_counter == (NUM_F_BLOCKS + 1)) && deserial_valid;
  assign is_F_block = (current_counter > 0) && (!is_G_block) && deserial_valid;
  assign is_nonce_only = (current_counter == 0) && deserial_valid;

  // remember that AES(nonce || 0) is xor-ed against the first F block
  // this is technically inefficient but keep it simple for now wtvr
  logic [31:0] aes_counter = is_G_block ? TAG_MASK_COUNTER : current_counter - 1;

  logic [127:0] aes_dout;
  logic         aes_dout_valid;

  logic         is_G_block_post_aes;

  aes encrypt (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(is_G_block | is_F_block),
      // we feed in zeros to compute AES_K(J0) after all the Fs are done, similar to encryptor
      .data_in(is_G_block ? 128'b0 : intermediate_data),
      .nonce(current_nonce),
      .counter(current_counter),
      .secret(secret),
      .encrypted_out(aes_dout),
      .encrypted_out_valid(aes_dout_valid)
  );
  delay #(
      .DELAY(AES_DELAY),
      .WIDTH(1+1)
  ) pipeline_aes_sync (
      .clk(clk),
      .en(en),
      .din ({is_G_block, up_tlast}),
      .dout({out_is_G_block, tlast})
  );

  // ghash on NFFF...F but NOT the last G
  logic [127:0] raw_ghash;

  ghasher validator (
      .clk(clk),
      .rst(rst),
      .en(down_ready),
      .data_in_valid(is_nonce_only | is_F_block),
      .data_in(intermediate_data),
      .restart(current_counter == 0),  // the N block starts a new sequence
      .seed(128'b0),
      .secret(hash_secret),
      .data_out(raw_ghash)
  );

  logic [127:0] data_post_ghash_pipe;
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(128)
  ) pipeline_data_G (
      .clk (clk),
      .en  (down_ready),
      .din (intermediate_data),
      .dout(data_post_ghash_pipe)
  );

  // to save 1280 flip flops,
  // we XOR ghash and T first, which should exactly equal AES_K(J0) since 
  // XOR is invertible. then we will check for correctness at the very end of the pipeline
  logic [127:0] computed_mask;

  delay #(
      .DELAY(AES_DELAY - GHASH_DELAY), // WARNING: this requires AES_DELAY > GHASH_DELAY!
      .WIDTH(128)
  ) pipeline_aes_sync (
      .clk(clk),
      .en(en),
      .din (raw_ghash ^ data_post_ghash_pipe),
      .dout(computed_mask)
  );

  assign out_ghash_correct = (aes_dout == computed_mask);
  assign valid = aes_dout_valid;
  assign data_out = aes_dout;

endmodule

// submodule of decryptor that keeps track of where we are in a NFFF...G string
module decryptor_deserializer #(
  NUM_F_BLOCKS = 80
) (
  input wire clk,
  input wire rst,
  input wire en,

  input wire [127:0] up_data,
  input wire up_is_hash,

  input wire data_in_valid,

  output logic [127:0] data_out,
  output logic [ 95:0] nonce_out,
  output logic [ 31:0] counter_out,
  output logic         data_out_valid
);

  evt_counter_32 #(
      .MAX_COUNT(NUM_F_BLOCKS)
  ) cntr (
      .clk  (clk),
      .rst  (rst),
      .evt  (data_in_valid && en && !inserting_mask),
      .count(block_count)
  );

  logic last_is_hash;

  always_ff (posedge clk) begin 
    last_is_hash <= up_is_hash;
    if (rst) begin 
      data_out <= '0;
      nonce_out <= '0;
      counter_out <= '0;
      data_out_valid <= '0;
    end else if (en) begin 
      data_out_valid <= 1'b0;
      if (data_in_valid) begin 
        data_out_valid <= 1'b1;
        data_out <= up_data;
        if (last_is_hash) begin // we are receiving a new row
          counter_out <= '0;
          nonce_out <= up_data[127:32];
        end else begin 
          counter_out <= counter_out + 1;
        end
      end
    end
  end

endmodule

module decryptor_stager #(
    NUM_F_BLOCKS = 80
) (
  input wire clk,
  input wire rst,

  input wire [127:0] up_data,
  input wire up_tlast,
  input wire up_is_G_block,
  input wire up_ghash_correct,

  // EVERY MODULE NEEDS THESE FOUR WIRES!!!
  input  wire  up_valid,
  input  wire  down_ready,
  output logic ready,
  output logic valid,

  output logic [127:0] data_out,
  output logic [ 23:0] memrequest_addr  // may need to change
  );

  endmodule

  `default_nettype wire
