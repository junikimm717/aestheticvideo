
module tm_choice (
    input  wire  [7:0] d,
    output logic [8:0] q_m
);



  //your code here, friend

  // alright, so we need to figure out the number of ones.
  logic [3:0] sm;
  assign sm =
    {3'b0, d[0]} +
    {3'b0, d[1]} +
    {3'b0, d[2]} +
    {3'b0, d[3]} +
    {3'b0, d[4]} +
    {3'b0, d[5]} +
    {3'b0, d[6]} +
    {3'b0, d[7]};

  always_comb begin
    // this indicates whether we used xor.
    q_m[8] = (sm < 4) || (sm == 4 && d[0]);
    q_m[0] = d[0];
    q_m[1] = q_m[0] ^ d[1] ^ !q_m[8];
    q_m[2] = q_m[1] ^ d[2] ^ !q_m[8];
    q_m[3] = q_m[2] ^ d[3] ^ !q_m[8];
    q_m[4] = q_m[3] ^ d[4] ^ !q_m[8];
    q_m[5] = q_m[4] ^ d[5] ^ !q_m[8];
    q_m[6] = q_m[5] ^ d[6] ^ !q_m[8];
    q_m[7] = q_m[6] ^ d[7] ^ !q_m[8];
  end

endmodule  //end tm_choice
