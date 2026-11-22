`timescale 1ns / 1ps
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

// combinationally stacks two BRAMS together 
// to pretend its one wide BRAM
module bram_bank #(
  parameter int RAM_WIDTH = 129,
  parameter int RAM_DEPTH = 80
) (
  input wire clk,
  input wire rst,
  input wire wen,
  input wire [$clog2(RAM_DEPTH-1)-1:0] write_addr,  
  input wire [$clog2(RAM_DEPTH-1)-1:0] read_addr, 
  input wire [RAM_WIDTH-1:0] write_in,
  output logic [RAM_WIDTH-1:0] read_out
);
  localparam int TOP_WIDTH = RAM_WIDTH / 2;
  localparam int BOTTOM_WIDTH = RAM_WIDTH - TOP_WIDTH;

  logic [TOP_WIDTH-1:0]    read_out_top;
  logic [BOTTOM_WIDTH-1:0] read_out_bottom;
  assign read_out = {read_out_top, read_out_bottom};

  // NOTE: we use side A for write only, B for read only
  xilinx_true_dual_port_read_first_2_clock_ram #(
    .RAM_WIDTH(TOP_WIDTH), 
    .RAM_DEPTH(RAM_DEPTH) 
  ) top_half (
    .addra(write_addr), 
    .clka(clk),
    .wea(wen),
    .dina(write_in[RAM_WIDTH-1:BOTTOM_WIDTH]),
    .ena(1'b1),
    .regcea(1'b1),
    .rsta(rst),
    .douta(), // this side is always writeonly
    .addrb(read_addr),
    .dinb('0),
    .clkb(clk),
    .web(1'b0), // this side is always readonly
    .enb(1'b1),
    .rstb(rst),
    .regceb(1'b1),
    .doutb(read_out_top)
  );

  xilinx_true_dual_port_read_first_2_clock_ram #(
    .RAM_WIDTH(BOTTOM_WIDTH), 
    .RAM_DEPTH(RAM_DEPTH) 
  ) bottom_half (
    .addra(write_addr), 
    .clka(clk),
    .wea(wen),
    .dina(write_in[BOTTOM_WIDTH-1:0]),
    .ena(1'b1),
    .regcea(1'b1),
    .rsta(rst),
    .douta(), // this side is always writeonly
    .addrb(read_addr),
    .dinb('0),
    .clkb(clk),
    .web(1'b0), // this side is always readonly
    .enb(1'b1),
    .rstb(rst),
    .regceb(1'b1),
    .doutb(read_out_bottom)
  );
endmodule

`default_nettype wire
