`include "constants.svh"
`default_nettype none
module encrypt_siggen #(
  NUM_F_BLOCKS = 80,
) (
    input wire clk,
    input wire rst,

    input wire down_ready,
    input wire up_valid,

    output logic [127:0] dout,
    output logic [ 95:0] nonce,
    output logic [ 31:0] counter
);

endmodule


module encryptor #(
  NUM_F_BLOCKS = 80,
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

  encrypt_siggen generator (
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
    end else if (down_ready) begin
      // backpressure
    end
  end
endmodule

// this is another axi module that eats the signals from the encryptor.
module encryption_serializer #(
  NUM_F_BLOCKS = 80,
) (
    input wire clk,
    input wire rst,

    input wire [127:0] up_fin,
    input wire [127:0] up_ghash,
    input wire [95:0] up_nonce,
    input wire [31:0] up_counter,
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
  // TODO: instantiate an FSM and GHASH module.
  always_ff @(posedge clk) begin
    if (rst) begin
      // reset
    end else if (down_ready) begin
      // backpressure
    end
  end

endmodule
`default_nettype wire
