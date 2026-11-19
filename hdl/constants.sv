package constants;
  localparam int GHASH_DELAY = 1;
  localparam int AES_DELAY = 11;
  localparam int NUM_F_BLOCKS_PER_SEQUENCE = 80;  // 640 x 16 / 128
  // AES counter for the block that makes the tag mask. Data never uses it.
  localparam logic [31:0] TAG_MASK_COUNTER = 32'hFFFF_FFFF;

  // clk shared by sender and receiver. see pipeline_clk_wiz.v
  // Actual frequency is MULT / DIV / OUT_DIV.
  localparam real PIPELINE_CLK_MULT    = 10.0;
  localparam int  PIPELINE_CLK_DIV     = 1;
  localparam real PIPELINE_CLK_OUT_DIV = 10.0;
  // TODO: add more delay constants as needed!
endpackage
