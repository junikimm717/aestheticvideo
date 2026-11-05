`default_nettype none
module decryptor (
    input wire clk,
    input wire rst,

    input wire [127:0] up_data,
    input wire up_is_hash,

    // EVERY MODULE NEEDS THESE FOUR WIRES!!!
    input  wire  up_valid,
    input  wire  down_ready,
    output logic ready,
    output logic valid,

    output logic [127:0] up_fin,
    output logic [127:0] up_ghash,
    output logic [ 95:0] up_nonce,
    output logic [ 31:0] up_counter
);

  logic [127:0] gen_dout;
  logic [95:0] gen_nonce;
  logic [31:0] gen_counter;

  encrypt_siggen generator(
    .clk(clk),
    .rst(rst),
    .up_valid(up_valid),
    .down_ready(down_ready),
    .dout(gen_dout),
    .nonce(gen_nonce),
    .counter(gen_counter)
  );

  // TODO: sconnect up siggten, the aes algorithm, and backpressure logic with
  // the ghash
  always_ff @(posedge clk) begin
    if (rst) begin
      // reset
    end else if (down_ready) begin
      // backpressure
    end
  end
endmodule
`default_nettype wire

