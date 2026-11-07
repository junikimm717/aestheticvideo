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

// implements multiplication on Galois finite field 
// of 2^128 elements
module multiply(
  input wire   [127:0] X,
  input wire   [127:0] Y,
  output logic [127:0] out
);

  logic [127:0] Z [128:0];
  logic [127:0] V [127:0];

  logic [127:0] R = (128'b1110_0001) << 120;

  genvar i;

  assign Z[0] = 128'b0;
  generate
    for (i=0; i<128; i+=1) begin 
      assign Z[i+1] = X[i] ? Z[i] ^ V[i] : Z[i];
    end
  endgenerate

  assign V[0] = Y;
  generate
    for (i=0; i<127; i+=1) begin 
      logic lsb;
      logic [127:0] shifted;
      assign shifted = V[i] >> 1;
      assign lsb = V[i][0];
      assign V[i+1] = lsb ? shifted ^ R : shifted;
    end
  endgenerate

  assign out = Z[128];

endmodule

module ghash(
  input wire clk,
  input wire rst,
  input wire en,

  input wire data_in_valid,
  input wire [127:0] data_in,

  input wire [127:0] secret,

  output logic [127:0] data_out
);

  logic [127:0] mul_out;
  multiply mul (
    .X(data_out ^ data_in), .Y(secret), .out(mul_out)
  );

  always_ff @(posedge clk) begin 
    if (rst) begin 
      data_out <= '0;
    end else if (en) begin 
      if (data_in_valid) begin 
        data_out <= mul_out;
      end
    end
  end

endmodule
`default_nettype wire
