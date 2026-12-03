`timescale 1ns / 1ps
`default_nettype none

// top 64 bits are for nonce, we keep the counter for the bottom 32.
// So the top 64 bits only really need to be regenerated once every 40 seconds
// or so which is good enough and we beat that easily.
module nonce_gen (
    input wire clk,
    input wire rst,
    output logic [95:0] nonce
);
  logic       trng_valid;
  logic [7:0] trng_data;

`ifdef NEOTRNG
  // see neotrng readme, turned from vhdl to verilog
  neoTRNG #(
      .NUM_CELLS    (3),
      .NUM_INV_START(5),
      .NUM_RAW_BITS (64),
      .SIM_MODE     (0)
  ) neoTRNG_inst (
      .clk_i   (clk),
      .rstn_i  (!rst),
      .enable_i(1'b1),
      .valid_o (trng_valid),
      .data_o  (trng_data)
  );
`else
  assign trng_valid = 1'b0;
  assign trng_data  = 8'b0;
`endif

  always_ff @(posedge clk) begin
    if (rst) begin
      nonce <= 96'b0;
    end else begin
      nonce[31:0] <= nonce[31:0] + 32'd1;
      if (trng_valid) begin
        nonce[95:32] <= {nonce[87:32], trng_data};
      end
    end
  end
endmodule

module aes (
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

  localparam logic [79:0] RCON = 80'h01020408102040801b36;

  logic [10:0][127:0] state;
  logic [ 9:0][127:0] round_key;
  logic [ 9:0][127:0] data;
  logic [10:0]        valid;

  logic [10:1][127:0] key_next;
  logic [10:1][127:0] round_out;

  generate
    for (genvar i = 1; i <= 10; i++) begin : rounds
      aes_key_expand #(
          .RCON(RCON[87-8*i-:8])
      ) expand (
          .key(round_key[i-1]),
          .next_key(key_next[i])
      );
      aes_round #(
          .LAST(i == 10)
      ) round (
          .state(state[i-1]),
          .round_key(key_next[i]),
          .out(round_out[i])
      );
    end
  endgenerate

  always_ff @(posedge clk) begin
    if (rst) begin
      valid <= '0;
    end else if (en) begin
      state[0]     <= {nonce, counter} ^ secret;
      round_key[0] <= secret;
      data[0]      <= data_in;
      valid        <= {valid[9:0], data_in_valid};
      for (int i = 1; i < 10; i++) begin
        state[i]     <= round_out[i];
        round_key[i] <= key_next[i];
        data[i]      <= data[i-1];
      end
      state[10] <= round_out[10] ^ data[9];
    end
  end

  assign encrypted_out = state[10];
  assign encrypted_out_valid = valid[10];

endmodule

module aes_sbox (
    input  wire  [7:0] x,
    output logic [7:0] y
);
  // lookup table LMAO (see utils.py) I ain't implementing the verilog for this.
  localparam logic [2047:0] SBOX = {
    256'h637c777bf26b6fc53001672bfed7ab76ca82c97dfa5947f0add4a2af9ca472c0,
    256'hb7fd9326363ff7cc34a5e5f171d8311504c723c31896059a071280e2eb27b275,
    256'h09832c1a1b6e5aa0523bd6b329e32f8453d100ed20fcb15b6acbbe394a4c58cf,
    256'hd0efaafb434d338545f9027f503c9fa851a3408f929d38f5bcb6da2110fff3d2,
    256'hcd0c13ec5f974417c4a77e3d645d197360814fdc222a908846eeb814de5e0bdb,
    256'he0323a0a4906245cc2d3ac629195e479e7c8376d8dd54ea96c56f4ea657aae08,
    256'hba78252e1ca6b4c6e8dd741f4bbd8b8a703eb5664803f60e613557b986c11d9e,
    256'he1f8981169d98e949b1e87e9ce5528df8ca1890dbfe6426841992d0fb054bb16
  };
  assign y = SBOX[2047-8*x-:8];
endmodule

module aes_round #(
    LAST = 0
) (
    input  wire  [127:0] state,
    input  wire  [127:0] round_key,
    output logic [127:0] out
);
  logic [127:0] subbed;
  logic [127:0] shifted;
  logic [127:0] mixed;

  genvar i, r, c;
  generate
    for (i = 0; i < 16; i += 1) begin : sub
      // generate the sbox values.
      aes_sbox sbox (
          .x(state[127-8*i-:8]),
          .y(subbed[127-8*i-:8])
      );
    end

    // It's COLUMN FIRST!!!!!
    for (r = 0; r < 4; r += 1) begin : shift_row
      for (c = 0; c < 4; c += 1) begin : shift_col
        assign shifted[127-8*(r+4*c)-:8] = subbed[127-8*(r+4*((c+r)%4))-:8];
      end
    end

    /*
      MIX_MATRIX = [
          [2, 3, 1, 1],
          [1, 2, 3, 1],
          [1, 1, 2, 3],
          [3, 1, 1, 2],
      ]
    */

    for (c = 0; c < 4; c += 1) begin : mix
      logic [7:0] a0, a1, a2, a3;
      logic [7:0] x0, x1, x2, x3;
      assign {a0, a1, a2, a3} = shifted[127-32*c-:32];
      assign x0 = {a0[6:0], 1'b0} ^ (a0[7] ? 8'h1b : 8'h00);
      assign x1 = {a1[6:0], 1'b0} ^ (a1[7] ? 8'h1b : 8'h00);
      assign x2 = {a2[6:0], 1'b0} ^ (a2[7] ? 8'h1b : 8'h00);
      assign x3 = {a3[6:0], 1'b0} ^ (a3[7] ? 8'h1b : 8'h00);
      assign mixed[127-32*c-:32] = {
        x0 ^ x1 ^ a1 ^ a2 ^ a3,  // 2 3 1 1
        a0 ^ x1 ^ x2 ^ a2 ^ a3,  // 1 2 3 1
        a0 ^ a1 ^ x2 ^ x3 ^ a3,  // 1 1 2 3
        x0 ^ a0 ^ a1 ^ a2 ^ x3  // 3 1 1 2
      };
    end
  endgenerate

  assign out = (LAST ? shifted : mixed) ^ round_key;
endmodule

module aes_key_expand #(
    RCON = 8'h01
) (
    input  wire  [127:0] key,
    output logic [127:0] next_key
);
  logic [31:0] t;

  aes_sbox s0 (
      .x(key[23:16]),
      .y(t[31:24])
  );
  aes_sbox s1 (
      .x(key[15:8]),
      .y(t[23:16])
  );
  aes_sbox s2 (
      .x(key[7:0]),
      .y(t[15:8])
  );
  aes_sbox s3 (
      .x(key[31:24]),
      .y(t[7:0])
  );

  // THIS WORKS BECAUSE THE ARRAY IS COLUMN-FIRST
  assign next_key[127:96] = key[127:96] ^ t ^ {RCON, 24'b0};
  assign next_key[95:64]  = key[95:64] ^ next_key[127:96];
  assign next_key[63:32]  = key[63:32] ^ next_key[95:64];
  assign next_key[31:0]   = key[31:0] ^ next_key[63:32];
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
    POLY  = (128'b1110_0001) << 120
) (
    input  wire  [WIDTH-1:0] X,
    input  wire  [WIDTH-1:0] Y,
    output logic [WIDTH-1:0] out
);

  logic [WIDTH-1:0] Z [  WIDTH:0];
  logic [WIDTH-1:0] V [WIDTH-1:0];

  logic [WIDTH-1:0] R;
  assign R = POLY;

  genvar i;

  assign Z[0] = '0;
  generate
    for (i = 0; i < WIDTH; i += 1) begin
      assign Z[i+1] = X[WIDTH-1-i] ? Z[i] ^ V[i] : Z[i];
    end
  endgenerate

  assign V[0] = Y;
  generate
    for (i = 0; i < WIDTH - 1; i += 1) begin
      logic lsb;
      logic [WIDTH-1:0] shifted;
      assign shifted = V[i] >> 1;
      assign lsb = V[i][0];
      assign V[i+1] = lsb ? shifted ^ R : shifted;
    end
  endgenerate

  assign out = Z[WIDTH];

endmodule

module ghasher (
    input wire clk,
    input wire rst,
    input wire en,

    input wire data_in_valid,
    input wire [127:0] data_in,

    // On the first block of a sequence, hash from seed instead of data_out.
    input wire restart,
    input wire [127:0] seed,

    input wire [127:0] secret,

    output logic [127:0] data_out,
    output logic data_out_valid
);

  logic [127:0] mul_out;
  multiply mul (
      .X  ((restart ? seed : data_out) ^ data_in),
      .Y  (secret),
      .out(mul_out)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      data_out <= '0;
      data_out_valid <= 1'b0;
    end else if (en) begin
      data_out_valid <= data_in_valid;
      if (data_in_valid) begin
        data_out <= mul_out;
      end
    end
  end

endmodule
`default_nettype wire
