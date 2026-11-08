`default_nettype none
module delay #(
    parameter int WIDTH = 8,
    parameter int DELAY = 2
) (
    input  wire             clk,
    input  wire             en,
    input  wire [WIDTH-1:0] din,
    output wire [WIDTH-1:0] dout
);
  logic [WIDTH-1:0] pipeline[DELAY:1];

  assign dout = pipeline[DELAY];

  always_ff @(posedge clk) begin
    if (en) begin
      pipeline[1] <= din;
      for (int i = 2; i <= DELAY; i++) pipeline[i] <= pipeline[i-1];
    end
  end
endmodule
`default_nettype wire
