package constants;
  localparam int GHASH_DELAY = 1;
  localparam int AES_DELAY = 11;
  localparam int NUM_F_BLOCKS_PER_SEQUENCE = 80;  // 640 x 16 / 128
  // AES counter for the block that makes the tag mask. Data never uses it.
  localparam logic [31:0] TAG_MASK_COUNTER = 32'hFFFF_FFFF;
  // TODO: add more delay constants as needed!
endpackage
