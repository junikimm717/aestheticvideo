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

  logic [127:0] intermediate_data;
  logic [ 95:0] current_nonce;
  logic [ 31:0] current_counter;
  logic         deserial_valid;

  decryptor_deserializer deserial (
      .clk(clk),
      .rst(rst),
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
  assign is_G_block = (current_counter == (NUM_F_BLOCKS + 1)) && data_out_valid;
  assign is_F_block = (current_counter > 0) && (!is_G_block) && data_out_valid;

  // ghash on NFFF...F but NOT the last G
  logic [127:0] ghash_out;

  ghasher validator (
      .clk(clk),
      .rst(rst),
      .en(down_ready),
      .data_in_valid(!is_G_block),
      .data_in(intermediate_data),
      .restart(current_counter == 0),  // the N block starts a new sequence
      .seed(128'b0),
      .secret(hash_secret),
      .data_out(ghash_out)
  );

  logic         is_G_post_ghash_pipe;
  logic [127:0] data_post_ghash_pipe;
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(1)
  ) pipeline_is_G (
      .clk (clk),
      .en  (down_ready),
      .din (is_G_block),
      .dout(is_G_post_ghash_pipe)
  );
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(128)
  ) pipeline_data_G (
      .clk (clk),
      .en  (down_ready),
      .din (intermediate_data),
      .dout(data_post_ghash_pipe)
  );

  // TODO: we need to implement the same tag xor system that we have in the
  // encryptor!
  logic ghash_correct;
  assign ghash_correct = (data_post_ghash_pipe == ghash_out);

  //TODO: we may need to add additional pipelines
  assign out_is_G_block = is_G_post_ghash_pipe;
  assign out_ghash_correct = ghash_correct;

  // TODO: connect up the aes algorithm
  always_ff @(posedge clk) begin
    if (rst) begin
      // reset
    end else if (down_ready) begin
      // backpressure
    end
  end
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
