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

// implements multiplication on Galois finite field of 2^128 elements
// note that ALL POLYNOMIALS ARE LITTLE ENDIAN
// which means that the TOP X[127] and Y[127] actually correspond 
// to the x^0 coefficient, and the BOTTOM X[0] and Y[0] correspond 
// to the x^127 coefficient
// for instance, the default poly is x^128 + x^7 + x^2 + x + 1
// of course, the x^128 is implicit. the actual polynomial 
// is technically R || 1 (see spec)
module multiply #(
  WIDTH = 128,
  POLY = (128'b1110_0001) << 120
)(
  input wire   [WIDTH-1:0] X,
  input wire   [WIDTH-1:0] Y,
  output logic [WIDTH-1:0] out
);

  logic [WIDTH-1:0] Z [WIDTH:0];
  logic [WIDTH-1:0] V [WIDTH-1:0];

  logic [WIDTH-1:0] R;
  assign R = POLY;

  genvar i;

  assign Z[0] = '0;
  generate
    for (i=0; i<WIDTH; i+=1) begin 
      assign Z[i+1] = X[WIDTH-1-i] ? Z[i] ^ V[i] : Z[i];
    end
  endgenerate

  assign V[0] = Y;
  generate
    for (i=0; i<WIDTH-1; i+=1) begin 
      logic lsb;
      logic [WIDTH-1:0] shifted;
      assign shifted = V[i] >> 1;
      assign lsb = V[i][0];
      assign V[i+1] = lsb ? shifted ^ R : shifted;
    end
  endgenerate

  assign out = Z[WIDTH];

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
