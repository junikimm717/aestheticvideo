`timescale 1ns / 1ps
`default_nettype none

module evt_counter_32 #(
    parameter MAX_COUNT = (1 << 31)
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         evt,
    output logic [31:0] count
);
  always_ff @(posedge clk) begin
    if (rst) begin
      count <= 32'b0;
    end else begin
      if (evt) begin
        count <= (count >= MAX_COUNT - 1) ? 0 : count + 1;
      end
      /* your code here */
    end
  end
endmodule

module evt_counter_64 #(
    parameter MAX_COUNT = (1 << 63)
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         evt,
    output logic [63:0] count
);
  always_ff @(posedge clk) begin
    if (rst) begin
      count <= 64'b0;
    end else begin
      if (evt) begin
        count <= (count >= MAX_COUNT - 1) ? 0 : count + 64'b1;
      end
      /* your code here */
    end
  end
endmodule

module evt_counter #(
    parameter MAX_COUNT = (1 << 23)
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         evt,
    output logic [23:0] count
);
  always_ff @(posedge clk) begin
    if (rst) begin
      count <= 16'b0;
    end else begin
      if (evt) begin
        count <= (count >= MAX_COUNT - 1) ? 0 : count + 1;
      end
      /* your code here */
    end
  end
endmodule
`default_nettype wire
