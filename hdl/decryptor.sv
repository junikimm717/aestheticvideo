`timescale 1ns / 1ps
`default_nettype none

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

  logic en;
  assign en = !valid | down_ready;
  // Unlike the encryptor, we get a free cycle when G is set to use to 
  // compute AES_K(J0) with!
  // this perfectly sets up the pipelining so AES_K(J0) is exactly ready 
  // when our ghash is
  assign ready = en;

  logic [127:0] intermediate_data;
  logic [ 95:0] current_nonce;
  logic [ 31:0] current_counter;
  logic         current_counter_is_zero; // literally  just current_counter == 0
  logic         deserial_valid;

  decryptor_deserializer #(
    .NUM_F_BLOCKS(NUM_F_BLOCKS)
  ) deserial (
    .clk(clk),
    .rst(rst),
    .en(en),
    .up_data(up_data),
    .up_is_hash(up_is_hash),
    .data_in_valid(up_valid),

    .nonce_out(current_nonce),
    .counter_out(current_counter),
    .counter_out_is_zero(current_counter_is_zero),
    .data_out_valid(deserial_valid)
  );

  // combinationally assign helper valid wires
  logic is_G_block;
  logic is_F_block;
  logic is_nonce_only;
  assign is_G_block = (current_counter == (NUM_F_BLOCKS + 1)) && deserial_valid;
  assign is_F_block = !current_counter_is_zero && (!is_G_block) && deserial_valid;
  assign is_nonce_only = current_counter_is_zero && deserial_valid;

  // remember that AES(nonce || 0) is xor-ed against the first F block
  // this is technically inefficient but keep it simple for now wtvr
  logic [31:0] aes_counter;
  assign aes_counter = is_G_block ? TAG_MASK_COUNTER : current_counter - 1;

  logic [127:0] aes_dout;
  logic         aes_dout_valid;

  logic         is_G_block_post_aes;

  aes decrypt (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(is_G_block | is_F_block),
      // we feed in zeros to compute AES_K(J0) after all the Fs are done, similar to encryptor
      .data_in(is_G_block ? 128'b0 : up_data),
      .nonce(current_nonce),
      .counter(aes_counter),
      .secret(secret),
      .encrypted_out(aes_dout),
      .encrypted_out_valid(aes_dout_valid)
  );
  delay #(
      .DELAY(AES_DELAY),
      .WIDTH(1)
  ) pipeline_aes_sync (
      .clk(clk),
      .en(en),
      .din(is_G_block),
      .dout(out_is_G_block)
  );

  // ghash on NFFF...F but NOT the last G
  logic [127:0] raw_ghash;

  ghasher validator (
      .clk(clk),
      .rst(rst),
      .en(en),
      .data_in_valid(is_nonce_only | is_F_block),
      .data_in(up_data),
      .restart(current_counter_is_zero),  // the N block starts a new sequence
      .seed(128'b0),
      .secret(hash_secret),
      .data_out(raw_ghash),
      .data_out_valid() // aes is_G pipeline takes care of this
  );

  logic [127:0] data_post_ghash_pipe;
  delay #(
      .DELAY(GHASH_DELAY),
      .WIDTH(128)
  ) pipeline_data_G (
      .clk (clk),
      .en  (en),
      .din (up_data),
      .dout(data_post_ghash_pipe)
  );

  // to save 1280 flip flops,
  // we XOR ghash and T first, which should exactly equal AES_K(J0) since 
  // XOR is invertible. then we will check for correctness at the very end of the pipeline
  logic [127:0] computed_mask;

  delay #(
      .DELAY(AES_DELAY - GHASH_DELAY), // WARNING: this requires AES_DELAY > GHASH_DELAY!
      .WIDTH(128)
  ) pipe_mask (
      .clk(clk),
      .en(en),
      .din (raw_ghash ^ data_post_ghash_pipe),
      .dout(computed_mask)
  );

  assign out_ghash_correct = (aes_dout == computed_mask);
  assign valid = aes_dout_valid;
  assign data_out = aes_dout;

  delay #(
      .DELAY(AES_DELAY), // remember that the deserializer has 1 delay!
      .WIDTH(1)
  ) pipeline_tlast (
      .clk(clk),
      .en(en),
      .din(up_tlast),
      .dout(tlast)
  );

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

  output logic [ 95:0] nonce_out,
  output logic [ 31:0] counter_out,
  output logic counter_out_is_zero,
  output logic         data_out_valid
);

  always_ff @(posedge clk) begin 
    if (rst) begin 
      nonce_out <= '0;
      counter_out <= '0;
      counter_out_is_zero <= 1'b1;
    end else if (en) begin 
      if (data_in_valid) begin 
        if (up_is_hash) begin // next piece of data will be a new row
          counter_out <= '0;
          counter_out_is_zero <= 1'b1;
        end else begin 
          counter_out <= counter_out + 1;
          counter_out_is_zero <= 1'b0;
        end
        if (counter_out == 0) begin // first piece of data in the new row
          nonce_out <= up_data[127:32];
        end
      end
    end
  end

  assign data_out_valid = (~rst) & data_in_valid;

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
  output logic         tlast
);

  // product fsm of 7x2
  // fallback: invalid data, sending out constant color
  // sending: sending correct data 
  // empty: no more data left to send 
  // recv: we are open to getting more data from upstream 
  // invalid: our buffer is filled with a row, and we were told its bad
  // valid: our buffer is filled with a row, and we were told its good
  typedef enum {
    // NOTE: [WRITING_BRAM_STATE] + [READING_BRAM_STATE]
    RECV_FALLBACK, // P is receiving, Q is sending fallback 
    RECV_SENDING, // P is receiving, Q is sending correct data
    RECV_EMPTY, // P is receiving, Q is idle
    INVALID_FALLBACK, // P is idle but we know its data is bad, Q sending fallback
    INVALID_SENDING, // P is idle but we know its data is bad, Q sending correct data
    VALID_FALLBACK, // P is idle but we know its data is good, Q sending fallback
    VALID_SENDING // P is idle but we know its data is good, Q sending correct data
  } stager_state;
  stager_state state;


  // write_complete && up_ghash_correct
  // write_complete

  // 1 if P is receiving and Q is sending, 0 otherwise 
  logic p_recv_q_send;

  localparam BRAM_ADDR_WIDTH = $clog2(NUM_F_BLOCKS);
  logic [BRAM_ADDR_WIDTH-1:0] write_addr, read_addr;

  // NOTE: We are reading from BRAM into downstream!
  // Upstream -> (write) BRAM (read) -> Downstream
  logic read_complete;
  assign read_complete = (read_addr == NUM_F_BLOCKS-1) && down_ready;

  logic write_complete;
  assign write_complete = up_valid && up_is_G_block;

  always_ff @(posedge clk) begin 
    if (rst) begin 
      state <= RECV_EMPTY;
      p_recv_q_send <= 1'b0;
    end else begin // we always update our state regardless of valid/ready
      case (state)
        // write_complete, up_ghash_correct, read_complete
        RECV_FALLBACK: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_FALLBACK : INVALID_FALLBACK);
            2'b01: state <= RECV_EMPTY;
            default: ;
          endcase
        end
        RECV_SENDING: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_SENDING : INVALID_SENDING);
            2'b01: state <= RECV_EMPTY;
            default: ;
          endcase
        end
        RECV_EMPTY: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin // impossible?
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            2'b10: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            2'b01: state <= RECV_EMPTY; // impossible?
            default: ;
          endcase
        end
        INVALID_FALLBACK: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin // impossible?
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            // TODO: how to handle impossible case?
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_FALLBACK : INVALID_FALLBACK); // impossible?
            2'b01: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= RECV_FALLBACK;
            end
            default: ;
          endcase
        end
        INVALID_SENDING: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin // impossible?
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            // TODO: how to handle impossible case?
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_SENDING : INVALID_SENDING); // impossible?
            2'b01: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= RECV_FALLBACK;
            end
            default: ;
          endcase
        end
        VALID_FALLBACK: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin // impossible?
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            // TODO: how to handle impossible case?
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_FALLBACK : INVALID_FALLBACK); // impossible?
            2'b01: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= RECV_SENDING;
            end
            default: ;
          endcase
        end
        VALID_SENDING: begin 
          case ({write_complete, read_complete}) 
            2'b11: begin // impossible?
              p_recv_q_send <= ~p_recv_q_send;
              state <= stager_state'(up_ghash_correct ? RECV_SENDING : RECV_FALLBACK); 
            end
            // TODO: how to handle impossible case?
            2'b10: state <= stager_state'(up_ghash_correct ? VALID_SENDING : INVALID_SENDING); // impossible?
            2'b01: begin 
              p_recv_q_send <= ~p_recv_q_send;
              state <= RECV_SENDING;
            end
            default: ;
          endcase
        end
      endcase
    end
  end

  assign ready = (state == RECV_FALLBACK) || (state == RECV_SENDING) || (state == RECV_EMPTY);

  logic write_F_block;
  assign write_F_block = ready && up_valid && (!up_is_G_block);

  logic wep, weq;

  assign wep = write_F_block && p_recv_q_send;
  assign weq = write_F_block && (!p_recv_q_send);

  logic bram_read_valid;
  assign bram_read_valid = down_ready && (state != RECV_EMPTY);

  logic [128:0] p_out, q_out;
  logic [128:0] data_in;
  assign data_in = {up_data, up_tlast};

  evt_counter #(
    .MAX_COUNT(NUM_F_BLOCKS)
  ) write_ctr (
    .clk(clk), .rst(rst || write_complete), .evt(write_F_block), .count(write_addr)
  );

  evt_counter #(
    .MAX_COUNT(NUM_F_BLOCKS)
  ) read_ctr (
    .clk(clk), .rst(rst), .evt(bram_read_valid), .count(read_addr)
  );

  bram_bank #(
      .RAM_WIDTH(129), // {data, tlast}
      .RAM_DEPTH(NUM_F_BLOCKS)) 
  bank_p (
      .clk(clk),
      .rst(rst),
      .wen(wep),
      .write_addr(write_addr), 
      .read_addr(read_addr),
      .write_in(data_in),
      .read_out(p_out)
  );

  bram_bank #(
      .RAM_WIDTH(129), 
      .RAM_DEPTH(NUM_F_BLOCKS)) 
  bank_q (
      .clk(clk),
      .rst(rst),
      .wen(weq),
      .write_addr(write_addr), 
      .read_addr(read_addr),
      .write_in(data_in),
      .read_out(q_out)
  );

  logic use_fallback;
  assign use_fallback = (state == RECV_FALLBACK) || 
    (state == INVALID_FALLBACK) || 
    (state == VALID_FALLBACK);

  logic bram_read_valid_post_bram;
  logic use_fallback_post_bram;
  logic p_recv_q_send_post_bram;

  delay #(
    .DELAY(2),
    .WIDTH(3)
  ) state_pipeline (
    // en is ALWAYS HIGH to be in lockstep with BRAMs, 
    // which are also always enabled
    .clk(clk), .en(1'b1), 
    .din({bram_read_valid, p_recv_q_send, use_fallback}),
    .dout({bram_read_valid_post_bram, p_recv_q_send_post_bram, use_fallback_post_bram})
  );

  // display magenta if the data is bad
  logic [127:0] fallback_data = 128'hf81f_f81f_f81f_f81f_f81f_f81f_f81f_f81f;

  logic [128:0] bram_out;
  assign bram_out = p_recv_q_send_post_bram ? q_out : p_out;

  // only replace the data with fallback, tlast still goes through!
  logic [128:0] fifo_in;
  assign fifo_in = use_fallback_post_bram ? {fallback_data, bram_out[0]} : bram_out;

  logic fifo_empty;

  command_fifo #(
    .DEPTH(4),
    .WIDTH(129)
  ) read_output_fifo (
    .clk(clk), .rst(rst), 
    .write(bram_read_valid_post_bram), 
    .command_in(fifo_in),
    .full(),
    .command_out({data_out, tlast}),
    .read(down_ready),
    .empty(fifo_empty)
  );

  assign valid = ~fifo_empty;

endmodule

`default_nettype wire
