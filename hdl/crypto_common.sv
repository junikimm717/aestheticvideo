`default_nettype none
module aes(
  input wire clk,
  input wire rst,

  input wire en,
  input wire data_in_valid,
  input wire [127:0] data_in,
  input wire [95:0] nonce,
  input wire [31:0] counter,

  input wire [127:0] secret,

  output logic [127:0] encrypted_out,
  output logic encrypted_out_valid
);
endmodule

module ghash(
  input wire clk,
  input wire rst,

  input wire data_in_valid,
  input wire [127:0] data_in,

  input wire [127:0] secret,

  output logic data_out_valid,
  output logic [127:0] data_out
);
endmodule
`default_nettype wire
