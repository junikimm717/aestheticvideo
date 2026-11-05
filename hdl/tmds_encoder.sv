`timescale 1ns / 1ps
`default_nettype none

module tmds_encoder (
    input wire clk,
    input wire rst,
    input wire [7:0] video_data,  // video data (red, green or blue)
    input wire [1:0] control,  //for blue set to {vs,hs}, else will be 0
    input wire video_enable,  // video data enable, to choose between control or video signal
    output logic [9:0] tmds
);

  logic [8:0] q_m;
  //you can assume a functioning (version of tm_choice for you.)
  tm_choice mtm (
      .d  (video_data),
      .q_m(q_m)
  );

  logic [4:0] diff;
  popcntdiff sd1 (
      .in (q_m[7:0]),
      .out(diff)
  );

  logic [4:0] count, newcount;
  logic [9:0] newtmds;

  always_comb begin
    if (rst) begin
      newtmds = 0;
      newcount = 0;
    end else if (!video_enable) begin
      case (control)
        0: newtmds = 10'b1101010100;
        1: newtmds = 10'b0010101011;
        2: newtmds = 10'b0101010100;
        default: newtmds = 10'b1010101011;
      endcase
      newcount = 0;
    end else begin
      // now, you're gonna do the insane chain.
      if (count == 0 || diff == 0) begin
        // the skibidi case
        newtmds[9]   = ~q_m[8];
        newtmds[8]   = q_m[8];
        newtmds[7:0] = q_m[8] ? q_m[7:0] : ~q_m[7:0];
        newcount  = q_m[8] == 0 ? count - diff : count + diff;
      end else if (count[4] == diff[4]) begin
        // invert
        newtmds[9]   = 1;
        newtmds[8]   = q_m[8];
        newtmds[7:0] = ~q_m[7:0];
        newcount  = count + (q_m[8] ? 2 : 0) - diff;
      end else begin
        // opposite direction, don't invert.
        newtmds[9]   = 0;
        newtmds[8]   = q_m[8];
        newtmds[7:0] = q_m[7:0];
        newcount  = count + (q_m[8] ? 0 : -2) + diff;
      end
    end
  end

  always_ff @(posedge clk) begin
    count <= newcount;
    tmds <= newtmds;
  end

  //your code here.
endmodule  //end tmds_encoder

module popcntdiff #(
    IN  = 8,
    OUT = 5
) (
    input  wire  [ IN-1:0] in,
    output logic [OUT-1:0] out
);
  always_comb begin
    out = 0;
    for (integer i = 0; i < IN; i++) begin
      out += OUT'(in[i] ? 1 : -1);
    end
  end
endmodule
`default_nettype wire
