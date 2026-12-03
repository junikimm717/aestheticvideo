package constants;
  localparam int GHASH_DELAY = 1;
  localparam int AES_DELAY = 11;
  localparam int NUM_F_BLOCKS_PER_SEQUENCE = 80;  // 640 x 16 / 128
  // AES counter for the block that makes the tag mask. Data never uses it.
  localparam logic [31:0] TAG_MASK_COUNTER = 32'hFFFF_FFFF;

  // see pipeline_clk_wiz.v. Actual frequency is MULT / DIV / OUT_DIV.
  localparam real PIPELINE_CLK_MULT    = 10.0;
  localparam int  PIPELINE_CLK_DIV     = 1;
`ifdef SENDER
  localparam real PIPELINE_CLK_OUT_DIV = 8.5;
`else
  localparam real PIPELINE_CLK_OUT_DIV = 10.0;
`endif

  // spi params that must be shared between sender and receiver
  // send_d[4:0] => copi
  // send_d[5]   => cs
  // send_d[6]   => dclk
  // send_ready  = receiver's ready, driven by the receiver (pmodb[7])
  // we send every word as  {is_hash, tlast, data[127:0]}
  localparam SPI_WORD_WIDTH = 1 + 1 + 128;
  localparam SPI_COPI_WIRES = 5;
endpackage
