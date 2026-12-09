`timescale 1ns / 1ps
`default_nettype none

module receiver_top_level(
        input wire          clk_100mhz,
        output logic [15:0] led,
        input wire [15:0]   sw,
        input wire [3:0]    btn,
        output logic [2:0]  rgb0,
        output logic [2:0]  rgb1,
        // we'll be receiving this from the SPI. see send_d in sender for counterpart.
        // 4:0 is copi, 5 is cs, 6 is dclk
        input wire [6:0]    receive_d,
        output logic        receive_ready, // backpressure to the sender's send_ready
        output logic [7:0]  pmoda, // debug signals into logic analyzer
        // seven segment
        output logic [3:0]  ss0_an,//anode control for upper four digits of seven-seg display
        output logic [3:0]  ss1_an,//anode control for lower four digits of seven-seg display
        output logic [6:0]  ss0_c, //cathode controls for the segments of upper four digits
        output logic [6:0]  ss1_c, //cathod controls for the segments of lower four digits
        // hdmi port
        output logic [2:0]  hdmi_tx_p, //hdmi output signals (positives) (blue, green, red)
        output logic [2:0]  hdmi_tx_n, //hdmi output signals (negatives) (blue, green, red)
        output logic        hdmi_clk_p, hdmi_clk_n, //differential hdmi clock
        // New for week 6: SDRAM (DDR3) ports
        inout wire [15:0]   ddr3_dq, //data input/output
        inout wire [1:0]    ddr3_dqs_n, //data input/output differential strobe (negative)
        inout wire [1:0]    ddr3_dqs_p, //data input/output differential strobe (positive)
        output wire [13:0]  ddr3_addr, //address
        output wire [2:0]   ddr3_ba, //bank address
        output wire         ddr3_ras_n, //row active strobe
        output wire         ddr3_cas_n, //column active strobe
        output wire         ddr3_we_n, //write enable
        output wire         ddr3_reset_n, //reset (active low!!!)
        output wire         ddr3_clk_p, //general differential clock (p)
        output wire         ddr3_clk_n, //general differential clock (n)
        output wire         ddr3_clke, //clock enable
        output wire [1:0]   ddr3_dm, //data mask
        output wire         ddr3_odt, //on-die termination (helps impedance match)
        output logic        uart_txd // UART FPGA->computer
);

    // shut up those RGBs
    assign rgb1 = 0; //rgb0 used for camera status

    // ------------------- CLOCK / RESET SINGALS -------------------

    logic          sys_rst_receiver;
    logic          sys_rst_pixel;
    logic          sys_rst_controller;
    logic          sys_rst_200mhz;

    // camera clock just becomes a reference 200mhz clock for the ddr3.
    logic          clk_200mhz;
    logic          clk_pixel;
    logic          clk_5x;
    logic          clk_xc;

    logic clk_200mhz_locked;
    logic clk_pixel_locked;
    logic lab06_clk_locked;

    logic          clk_100_passthrough;

    // clocking wizards to generate the clock speeds we need for our different domains
    cw_hdmi_clk_wiz wizard_hdmi(
        .sysclk(clk_100_passthrough),
        .clk_pixel(clk_pixel),
        .clk_tmds(clk_5x),
        // so uh evidently this is pedantically correct?
        .reset(!lab06_clk_locked),
        .locked(clk_pixel_locked)
    );

    logic clk_controller;
    logic clk_ddr3;
    logic i_ref_clk;
    logic clk_ddr3_90;

    lab06_clk_wiz lcw(
        .reset(btn[0]),
        .clk_in1(clk_100mhz),
        .clk_camera(clk_200mhz),
        .clk_xc(clk_xc),
        .clk_passthrough(clk_100_passthrough),
        .clk_controller(clk_controller),
        .clk_ddr3(clk_ddr3),
        .clk_ddr3_90(clk_ddr3_90),
        .locked(lab06_clk_locked)
    );

    assign i_ref_clk = clk_200mhz; // DDR3 reference clock, must be 200 MHz

    logic receiver_clk;
    logic receiver_clk_locked;

    pipeline_clk_wiz #(
        .MULT   (constants::PIPELINE_CLK_MULT),
        .DIV    (constants::PIPELINE_CLK_DIV),
        .OUT_DIV(constants::PIPELINE_CLK_OUT_DIV)
    ) receiver_cw (
        // evidently we can only lock onto the passthrough lock. Let's figure
        // out a way to change this if there is too much jitter.
        .clk_in1     (clk_100_passthrough),
        .reset       (!lab06_clk_locked),
        .clk_pipeline(receiver_clk),
        .locked      (receiver_clk_locked)
    );

    (* mark_debug = "true" *) wire ddr3_clk_locked;

    assign ddr3_clk_locked = lab06_clk_locked;
    assign clk_200mhz_locked = lab06_clk_locked;

    // video signal generator signals
    logic           h_sync_hdmi;
    logic           v_sync_hdmi;
    logic [10:0]    h_count_hdmi;
    logic [9:0]     v_count_hdmi;
    logic           active_draw_hdmi;
    logic           new_frame_hdmi;
    logic [5:0]     frame_count_hdmi;

    // rgb output values
    logic [7:0]     red,green,blue;

    // synchronizers to prevent metastability
    logic           sys_rst_receiver_buf [1:0];
    logic           sys_rst_pixel_buf [1:0];
    logic           sys_rst_controller_buf [1:0];
    logic           sys_rst_200mhz_buf [1:0];

    always_ff @(posedge clk_pixel )begin
        sys_rst_pixel_buf <= {btn[0], sys_rst_pixel_buf[1]};
    end
    assign sys_rst_pixel = sys_rst_pixel_buf[0] || !clk_pixel_locked;

    always_ff @(posedge clk_controller )begin
        sys_rst_controller_buf <= {btn[0], sys_rst_controller_buf[1]};
    end
    assign sys_rst_controller = sys_rst_controller_buf[0] || !ddr3_clk_locked;

    always_ff @(posedge receiver_clk) begin
        sys_rst_receiver_buf <= {btn[0], sys_rst_receiver_buf[1]};
    end
    assign sys_rst_receiver = sys_rst_receiver_buf[0] || !receiver_clk_locked;

    always_ff @(posedge clk_200mhz) begin
        sys_rst_200mhz_buf <= {btn[0], sys_rst_200mhz_buf[1]};
    end
    assign sys_rst_200mhz = sys_rst_200mhz_buf[0] || !clk_200mhz_locked;

    // ---------------- BEGIN RECEIVER PIPELINE ---------------- 
    // ---------------vvv CLK_200MHZ DOMAIN vvv-----------------

`ifdef ECC
    // pipeline spi input to avoid metastability 
    logic dclk_stable, cs_stable;
    logic [constants::SPI_COPI_WIRES-1:0] copi_stable;
    delay #(
      .WIDTH(1+1+constants::SPI_COPI_WIRES), .DELAY(2)
    ) spi_input_delay (
      .clk(clk_200mhz), .en(1'b1), 
      .din(receive_d), .dout({dclk_stable, cs_stable, copi_stable})
    );

    logic spi_to_decryptor_ready; // set by downstream
    logic spi_data_out_valid_spi_side; 
    logic [constants::ENCODED_MESSAGE_WIDTH-1:0] spi_data_out_spi_side; // to downstream
    spi_per #(
      .DATA_WIDTH(constants::ENCODED_MESSAGE_WIDTH),
      .NUM_COPI_WIRES(constants::SPI_COPI_WIRES)
    ) spi_in (
      .clk(clk_200mhz), .rst(sys_rst_200mhz),
      .cs(cs_stable), .copi(copi_stable), .dclk(dclk_stable), 
      .down_ready(spi_to_decryptor_ready),

      .data_out_valid(spi_data_out_valid_spi_side),
      .data_out(spi_data_out_spi_side),
      .ready(receive_ready)
    );

    // UPSTREAM: spi_in
    logic decryptor_ready; // set by downstream
    logic spi_to_decryptor_valid; 
    logic [constants::ENCODED_MESSAGE_WIDTH-1:0] spi_to_decryptor_data_out; 

    // we can't break apart anything yet, since we will have
    // the ecc in here eventually. Everything goes through the fifo, 
    // tlast signal is folded into data
    clockdomain_fifo #(
      .DEPTH(4096),
      .DATA_WIDTH(constants::ENCODED_MESSAGE_WIDTH), 
      .PROGFULL_DEPTH(8) // this is not actually relevant
    ) spi_to_decryptor (
      .sender_rst(sys_rst_200mhz),
      .sender_clk(clk_200mhz),
      .sender_axis_tvalid(spi_data_out_valid_spi_side),
      .sender_axis_tready(spi_to_decryptor_ready),
      .sender_axis_tdata(spi_data_out_spi_side),
      .sender_axis_tlast(1'b0),
      .sender_axis_prog_full(),
    // ---------------^^^ CLK_200MHZ DOMAIN ^^^-----------------
    // --------------vvv RECEIVER_CLK DOMAIN vvv----------------
      .receiver_clk(receiver_clk),
      .receiver_axis_tvalid(spi_to_decryptor_valid),
      .receiver_axis_tready(sw[1] ? decoder_ready : 1'b1),
      .receiver_axis_tdata(spi_to_decryptor_data_out),
      .receiver_axis_tlast(),
      .receiver_axis_prog_empty()
    );

    // convenience to check that our wires are correct (see sender)
    logic [6:0] ss_c;
    logic [constants::ENCODED_MESSAGE_WIDTH-1:0] sd;
    always_ff @(posedge receiver_clk) begin 
      if (sys_rst_receiver) begin 
        sd <= '0;
      end else if (spi_to_decryptor_valid) begin 
        sd <= spi_to_decryptor_data_out; 
      end
    end
    seven_segment_controller ssc (
      .clk(receiver_clk), 
      .rst(sys_rst_receiver), 
      .val({12'b0, 
        // should read ABCDE, for wires in positions 43210 mod 5
        sd[19], sd[14], sd[9], sd[4],
        sd[18], sd[13], sd[8], sd[3],
        sd[17], sd[12], sd[7], sd[2],
        sd[16], sd[11], sd[6], sd[1],
        sd[15], sd[10], sd[5], sd[0]
      }),
      .cat(ss_c),
      .an({ss0_an, ss1_an})
    );
    assign ss0_c = sw[1] ? '0 : ss_c;
    assign ss1_c = sw[1] ? '0 : ss_c;

    logic [constants::MESSAGE_WIDTH-1:0] ecc_data_out;
    logic         ecc_data_out_valid;
    // assign ecc_data_out = spi_to_decryptor_data_out;
    // assign ecc_data_out_valid = spi_to_decryptor_valid;
    logic decoder_ready;
    vt_block_decode #(
      .NUM_BLOCKS(26),
      .BLOCK_SIZE(constants::ECC_BLOCK_SIZE),
      .NUM_PARITY_BITS(constants::ECC_PARITY_BITS)
    ) decoder (
      .clk(receiver_clk),
      .rst(sys_rst_receiver),
      .data_in(spi_to_decryptor_data_out),
      .up_valid(spi_to_decryptor_valid),
      .down_ready(decryptor_ready),
      .valid(ecc_data_out_valid),
      .ready(decoder_ready),
      .data_out(ecc_data_out)
    );
`else
    // pipeline spi input to avoid metastability 
    logic dclk_stable, cs_stable;
    logic [constants::SPI_COPI_WIRES-1:0] copi_stable;
    delay #(
      .WIDTH(1+1+constants::SPI_COPI_WIRES), .DELAY(2)
    ) spi_input_delay (
      .clk(clk_200mhz), .en(1'b1), 
      .din(receive_d), .dout({dclk_stable, cs_stable, copi_stable})
    );

    logic spi_to_decryptor_ready; // set by downstream
    logic spi_data_out_valid_spi_side; 
    logic [constants::MESSAGE_WIDTH-1:0] spi_data_out_spi_side; // to downstream
    spi_per #(
      .DATA_WIDTH(constants::MESSAGE_WIDTH),
      .NUM_COPI_WIRES(constants::SPI_COPI_WIRES)
    ) spi_in (
      .clk(clk_200mhz), .rst(sys_rst_200mhz),
      .cs(cs_stable), .copi(copi_stable), .dclk(dclk_stable), 
      .down_ready(spi_to_decryptor_ready),

      .data_out_valid(spi_data_out_valid_spi_side),
      .data_out(spi_data_out_spi_side),
      .ready(receive_ready)
    );

    // UPSTREAM: spi_in
    logic decryptor_ready; // set by downstream
    logic spi_to_decryptor_valid; 
    logic [constants::MESSAGE_WIDTH-1:0] spi_to_decryptor_data_out; 

    // we can't break apart anything yet, since we will have
    // the ecc in here eventually. Everything goes through the fifo, 
    // tlast signal is folded into data
    clockdomain_fifo #(
      .DEPTH(32),
      .DATA_WIDTH(constants::MESSAGE_WIDTH), 
      .PROGFULL_DEPTH(8) // this is not actually relevant
    ) spi_to_decryptor (
      .sender_rst(sys_rst_200mhz),
      .sender_clk(clk_200mhz),
      .sender_axis_tvalid(spi_data_out_valid_spi_side),
      .sender_axis_tready(spi_to_decryptor_ready),
      .sender_axis_tdata(spi_data_out_spi_side),
      .sender_axis_tlast(1'b0),
      .sender_axis_prog_full(),
    // ---------------^^^ CLK_200MHZ DOMAIN ^^^-----------------
    // --------------vvv RECEIVER_CLK DOMAIN vvv----------------
      .receiver_clk(receiver_clk),
      .receiver_axis_tvalid(spi_to_decryptor_valid),
      .receiver_axis_tready(sw[1] ? decryptor_ready : 1'b1),
      .receiver_axis_tdata(spi_to_decryptor_data_out),
      .receiver_axis_tlast(),
      .receiver_axis_prog_empty()
    );

    // convenience to check that our wires are correct (see sender)
    logic [6:0] ss_c;
    logic [constants::MESSAGE_WIDTH-1:0] sd;
    always_ff @(posedge receiver_clk) begin 
      if (sys_rst_receiver) begin 
        sd <= '0;
      end else if (spi_to_decryptor_valid) begin 
        sd <= spi_to_decryptor_data_out; 
      end
    end
    seven_segment_controller ssc (
      .clk(receiver_clk), 
      .rst(sys_rst_receiver), 
      .val({12'b0, 
        // should read ABCDE, for wires in positions 43210 mod 5
        sd[19], sd[14], sd[9], sd[4],
        sd[18], sd[13], sd[8], sd[3],
        sd[17], sd[12], sd[7], sd[2],
        sd[16], sd[11], sd[6], sd[1],
        sd[15], sd[10], sd[5], sd[0]
      }),
      .cat(ss_c),
      .an({ss0_an, ss1_an})
    );
    assign ss0_c = sw[1] ? '0 : ss_c;
    assign ss1_c = sw[1] ? '0 : ss_c;

    // TODO: wire up ECC once initial test is good
    logic [constants::MESSAGE_WIDTH-1:0] ecc_data_out;
    logic         ecc_data_out_valid;
    assign ecc_data_out = spi_to_decryptor_data_out;
    assign ecc_data_out_valid = spi_to_decryptor_valid;
`endif

    logic [127:0] secret;
    logic [127:0] hash_secret;
    logic [127:0] raw_secret;
    logic [127:0] raw_hash_secret;
    logic         secrets_valid;

    secret_loader secrets(
        .clk(receiver_clk),
        .rst(sys_rst_receiver),
        .secret(raw_secret),
        .hash_secret(raw_hash_secret),
        .valid(secrets_valid)
    );

    assign secret = sw[2] ? raw_secret : raw_secret + 1;
    assign hash_secret = sw[3] ? raw_hash_secret : raw_hash_secret + 1;

    // Wait until keys are loaded (just to be safe)
    logic sys_rst_crypto;
    assign sys_rst_crypto = sys_rst_receiver || !secrets_valid;

    logic stager_ready; // set by downstream
    logic         decryptor_data_out_valid; 
    logic [127:0] decryptor_data_out; 
    logic         decryptor_tlast;
    logic         decryptor_is_G;
    logic         decryptor_ghash_correct;

    decryptor #(
      .NUM_F_BLOCKS(constants::NUM_F_BLOCKS_PER_SEQUENCE)
    ) decrypt (
      .clk(receiver_clk), 
      .rst(sys_rst_crypto),

      // {is_hash, tlast, data}
      .up_data(ecc_data_out[127:0]),
      .up_tlast(ecc_data_out[128]),
      .up_is_hash(ecc_data_out[129]),

      .secret(secret),
      .hash_secret(hash_secret),

      .up_valid(ecc_data_out_valid),
      .down_ready(stager_ready),
      .ready(decryptor_ready),
      .valid(decryptor_data_out_valid),

      .data_out(decryptor_data_out),
      .tlast(decryptor_tlast),
      .out_is_G_block(decryptor_is_G),
      .out_ghash_correct(decryptor_ghash_correct)
    );

    logic fb_chunk_in_tready; // set by downstream
    logic         stager_data_out_valid;
    logic [127:0] stager_data_out;
    logic         stager_tlast;

    logic decryptor_up_ghash_correct;
    assign decryptor_up_ghash_correct = sw[4] ? decryptor_ghash_correct : 1'b1;

    decryptor_stager #(
      .NUM_F_BLOCKS(constants::NUM_F_BLOCKS_PER_SEQUENCE)
    ) stager (
      .clk(receiver_clk), 
      .rst(sys_rst_crypto),

      .up_data(decryptor_data_out),
      .up_tlast(decryptor_tlast),
      .up_is_G_block(decryptor_is_G),
      .up_ghash_correct(decryptor_up_ghash_correct),

      .up_valid(decryptor_data_out_valid),
      .down_ready(fb_chunk_in_tready),
      .ready(stager_ready),
      .valid(stager_data_out_valid),

      .data_out(stager_data_out),
      .tlast(stager_tlast)
    );

    // logic [31:0] spi_to_decryptor_valid_count;
    // evt_counter_32 #(
    //     .MAX_COUNT(100000)
    // ) cntr (
    //     .clk  (receiver_clk),
    //     .rst  (sys_rst_receiver),
    //     .evt  (spi_to_decryptor_valid),
    //     .count(spi_to_decryptor_valid_count)
    // );

    logic [constants::SPI_COPI_WIRES-1:0] copi_stable_1, copi_stable_2;
    always_ff @(posedge receiver_clk) begin
      copi_stable_2 <= copi_stable_1;
      copi_stable_1 <= copi_stable;
    end

`ifdef ECC
    logic ecc_data_out_valid_1, ecc_data_out_valid_2;
    logic [129:0] ecc_data_out_1, ecc_data_out_2;
    logic [129:0] valid_ecc_data;

    always_ff @(posedge receiver_clk) begin
      ecc_data_out_valid_2 <= ecc_data_out_valid_1;
      ecc_data_out_valid_1 <= ecc_data_out_valid;
      ecc_data_out_2 <= ecc_data_out_1;
      ecc_data_out_1 <= ecc_data_out;
      if (sys_rst_receiver) begin
        valid_ecc_data <= 130'hABCD;
      end else if (ecc_data_out_valid_2) begin
        valid_ecc_data <= ecc_data_out_2;
      end
    end


  logic cs_stable_3, cs_stable_2, cs_stable_1;
  always_ff @(posedge receiver_clk) begin
    cs_stable_3 <= cs_stable_2;
    cs_stable_2 <= cs_stable_1;
    cs_stable_1 <= cs_stable;
  end

  logic [63:0] cs_falling_count;

  evt_counter_32 falling_cs_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(cs_stable_3 == 0 && cs_stable_2 == 1),
    .count(cs_falling_count)
  );

  logic [129:0] spi_debug;
  // different values in each copi chunk, so that we can uniquely determine errors
  assign spi_debug = 130'b00001_00010_00011_00100_00101_00110_00111_01000_01001_01010_01011_01100_01101_01110_01111_10000_10001_10010_10011_10100_10101_10110_10111_11000_11001_11010;

  logic [63:0] correct_ecc_data_count;
  logic [63:0] valid_ecc_data_count;

  evt_counter_64 correct_spi_data_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(valid_ecc_data == spi_debug && ecc_data_out_valid_2),
    .count(correct_ecc_data_count)
  );
  

  evt_counter_64 valid_ecc_data_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(ecc_data_out_valid),
    .count(valid_ecc_data_count)
  );

  logic is_correct_block_2, is_correct_block_1;
  logic is_block_2, is_block_1;
  always_ff @(posedge receiver_clk) begin
    is_correct_block_2 <= is_correct_block_1;
    is_correct_block_1 <= decryptor_data_out_valid & decryptor_is_G & decryptor_up_ghash_correct;

    is_block_2 <= is_block_1;
    is_block_1 <= decryptor_data_out_valid & decryptor_is_G;
  end

  logic [63:0] correct_block_count;
  logic [63:0] block_count;

  evt_counter_64 correct_block_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(is_correct_block_2),
    .count(correct_block_count)
  );

  evt_counter_64 block_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(is_block_2),
    .count(block_count)
  );

    uart_sampler #(
        .DATA_WIDTH(64+64+64+64+64 + constants::SPI_COPI_WIRES + constants::MESSAGE_WIDTH),
        .INPUT_CLOCK_FREQ(100000000 * constants::PIPELINE_CLK_MULT / constants::PIPELINE_CLK_DIV / constants::PIPELINE_CLK_OUT_DIV)
    ) sampler (
        .clk(receiver_clk),
        .rst(sys_rst_receiver),

        .din({correct_block_count, block_count, valid_ecc_data_count, correct_ecc_data_count, cs_falling_count, copi_stable_2, valid_ecc_data}),
        .dout(uart_txd)
    );
`else
    logic spi_data_out_valid_spi_side_1, spi_data_out_valid_spi_side_2;
    logic [constants::MESSAGE_WIDTH-1:0] spi_data_out_spi_side_1, spi_data_out_spi_side_2;
    logic [constants::MESSAGE_WIDTH-1:0] valid_spi_data;

    always_ff @(posedge receiver_clk) begin
      spi_data_out_valid_spi_side_2 <= spi_data_out_valid_spi_side_1;
      spi_data_out_valid_spi_side_1 <= spi_data_out_valid_spi_side;
      spi_data_out_spi_side_2 <= spi_data_out_spi_side_1;
      spi_data_out_spi_side_1 <= spi_data_out_spi_side;
      if (sys_rst_receiver) begin
        valid_spi_data <= 130'hABCD;
      end else if (spi_data_out_valid_spi_side_2) begin
        valid_spi_data <= spi_data_out_spi_side_2;
      end
    end


  logic cs_stable_3, cs_stable_2, cs_stable_1;
  always_ff @(posedge receiver_clk) begin
    cs_stable_3 <= cs_stable_2;
    cs_stable_2 <= cs_stable_1;
    cs_stable_1 <= cs_stable;
  end

  logic [63:0] cs_falling_count;

  evt_counter_32 falling_cs_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(cs_stable_3 == 0 && cs_stable_2 == 1),
    .count(cs_falling_count)
  );

  logic [129:0] spi_debug;
  // different values in each copi chunk, so that we can uniquely determine errors
  assign spi_debug = 130'b00001_00010_00011_00100_00101_00110_00111_01000_01001_01010_01011_01100_01101_01110_01111_10000_10001_10010_10011_10100_10101_10110_10111_11000_11001_11010;

  logic [63:0] correct_spi_data_count;
  logic [63:0] valid_spi_data_count;

  evt_counter_64 correct_spi_data_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(valid_spi_data == spi_debug && spi_data_out_valid_spi_side_2),
    .count(correct_spi_data_count)
  );
  

  evt_counter_64 valid_spi_data_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(spi_data_out_valid_spi_side_2),
    .count(valid_spi_data_count)
  );

  logic is_correct_block_2, is_correct_block_1;
  logic is_block_2, is_block_1;
  always_ff @(posedge receiver_clk) begin
    is_correct_block_2 <= is_correct_block_1;
    is_correct_block_1 <= decryptor_data_out_valid & decryptor_is_G & decryptor_up_ghash_correct;

    is_block_2 <= is_block_1;
    is_block_1 <= decryptor_data_out_valid & decryptor_is_G;
  end

  logic [63:0] correct_block_count;
  logic [63:0] block_count;

  evt_counter_64 correct_block_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(is_correct_block_2),
    .count(correct_block_count)
  );

  evt_counter_64 block_counter(
    .clk(receiver_clk),
    .rst(sys_rst_receiver),
    .evt(is_block_2),
    .count(block_count)
  );

    uart_sampler #(
        .DATA_WIDTH(64+64+64+64+64 + constants::SPI_COPI_WIRES + constants::MESSAGE_WIDTH),
        .INPUT_CLOCK_FREQ(100000000 * constants::PIPELINE_CLK_MULT / constants::PIPELINE_CLK_DIV / constants::PIPELINE_CLK_OUT_DIV)
    ) sampler (
        .clk(receiver_clk),
        .rst(sys_rst_receiver),

        .din({correct_block_count, block_count, valid_spi_data_count, correct_spi_data_count, cs_falling_count, copi_stable_2, valid_spi_data}),
        .dout(uart_txd)
    );
`endif

    // --------------^^^ RECEIVER_CLK DOMAIN ^^^----------------
    // ---------------- END RECEIVER PIPELINE ------------------

    logic [10:0]    camera_h_count;
    logic [9:0]     camera_v_count;
    logic [15:0]    camera_pixel;
    logic           camera_valid;

    assign camera_valid = 1'b0;
    assign camera_pixel = 16'b0;
    assign camera_h_count = 11'b0;
    assign camera_v_count = 10'b0;

    logic [15:0] frame_buff_dram; // data out of DRAM frame buffer

    // the high_definition_frame_buffer module does all of the
    // "top-level wiring" for the FIFOs, the stacker and unstacker
    // traffic generator, and the IP memory controller.
    // it needs:
    // 1. camera data input, to write to the frame buffer
    // 2. output connection to the HDMI output
    // 3. the wires that connect to our DRAM chip

    // The frame buffer's input side runs on receiver_clk: no camera here, so chunk_in (rows from the
    // receiver pipeline) is the only thing written, and the frame buffer's own FIFO carries it to
    // clk_controller. The camera inputs stay tied to 0.
    high_definition_frame_buffer highdef_fb(
        // Input data: chunk_in below; the camera ports are unused on the receiver
        .clk_input      (receiver_clk),
        .sys_rst_camera  (sys_rst_receiver),
        .camera_valid    (camera_valid),
        .camera_pixel    (camera_pixel[15:0]),
        .camera_h_count  (camera_h_count[10:0]),
        .camera_v_count  (camera_v_count[9:0]),

        // Output data to HDMI display pipeline
        .clk_output       (clk_pixel),
        .sys_rst_pixel   (sys_rst_pixel),
        .active_draw_hdmi(active_draw_hdmi),
        .h_count_hdmi    (h_count_hdmi[10:0]),
        .v_count_hdmi    (v_count_hdmi[9:0]),
        .frame_buff_dram (frame_buff_dram[15:0]),

        .chunk_in_tdata  (stager_data_out), 
        .chunk_in_tvalid (stager_data_out_valid), 
        .chunk_in_tlast  (stager_tlast), 
        .chunk_in_tready (fb_chunk_in_tready), 
        .chunk_out_tdata (),
        .chunk_out_tvalid(),
        .chunk_out_tlast (),
        .chunk_out_tready(1'b0),
        .chunk_out_mode  (1'b0), // receiver only uses the preview

        // Clock/reset signals for UberDDR3 controller
        .clk_controller  (clk_controller),
        .clk_ddr3        (clk_ddr3),
        .clk_ddr3_90     (clk_ddr3_90),
        .i_ref_clk       (i_ref_clk),
        .i_rst           (sys_rst_controller),
        .ddr3_clk_locked (ddr3_clk_locked),

        // Bus wires to connect FPGA to SDRAM chip
        .ddr3_dq         (ddr3_dq[15:0]),
        .ddr3_dqs_n      (ddr3_dqs_n[1:0]),
        .ddr3_dqs_p      (ddr3_dqs_p[1:0]),
        .ddr3_addr       (ddr3_addr[13:0]),
        .ddr3_ba         (ddr3_ba[2:0]),
        .ddr3_ras_n      (ddr3_ras_n),
        .ddr3_cas_n      (ddr3_cas_n),
        .ddr3_we_n       (ddr3_we_n),
        .ddr3_reset_n    (ddr3_reset_n),
        .ddr3_clk_p      (ddr3_clk_p),
        .ddr3_clk_n      (ddr3_clk_n),
        .ddr3_clke       (ddr3_clke),
        .ddr3_dm         (ddr3_dm[1:0]),
        .ddr3_odt        (ddr3_odt)
    );

    // display some activity signals on the LEDs
    assign led[15] = highdef_fb.memrequest_busy;
    assign led[14] = highdef_fb.memrequest_complete;
    assign led[13] = highdef_fb.memrequest_resp_data[4];
    assign led[12] = highdef_fb.memrequest_en;
    assign led[11] = highdef_fb.memrequest_write_enable;
    assign led[10] = highdef_fb.memrequest_addr[0];
    assign led[9] = highdef_fb.display_memclk_axis_tvalid;
    assign led[8] = highdef_fb.display_memclk_axis_tready;
    assign led[7] = highdef_fb.camera_memclk_axis_tvalid;
    assign led[6] = highdef_fb.camera_memclk_axis_tready;
    assign led[5] = 0;
    assign led[4] = spi_data_out_valid_spi_side;
    assign led[3:0] = 0;

    // NOTE: pmoda debug signals 
    assign pmoda[0] = spi_data_out_valid_spi_side;
    assign pmoda[1] = spi_to_decryptor_valid;
    assign pmoda[2] = spi_to_decryptor_data_out[0];
    assign pmoda[3] = receive_ready;
    assign pmoda[4] = receive_d[6]; // dclk
    assign pmoda[5] = receive_d[5]; // cs


    //split fame_buff into 3 8 bit color channels (5:6:5 adjusted accordingly)
    //remapped frame_buffer outputs with 8 bits for r, g, b
    logic [7:0] fb_red, fb_green, fb_blue;
    always_ff @(posedge clk_pixel)begin
      fb_red <= {frame_buff_dram[15:11],3'b0};
      fb_green <= {frame_buff_dram[10:5], 2'b0};
      fb_blue <= {frame_buff_dram[4:0],3'b0};
    end

    assign red = fb_red;
    assign green = fb_green;
    assign blue = fb_blue;

    // HDMI video signal generator
    video_sig_gen vsg(
        .pixel_clk(clk_pixel),
        .rst(sys_rst_pixel),
        .h_count(h_count_hdmi),
        .v_count(v_count_hdmi),
        .v_sync(v_sync_hdmi),
        .h_sync(h_sync_hdmi),
        .new_frame(new_frame_hdmi),
        .active_draw(active_draw_hdmi),
        .frame_count(frame_count_hdmi)
    );

    // HDMI Output: just like before!

    logic [9:0] tmds_10b [0:2]; //output of each TMDS encoder!
    logic       tmds_signal [2:0]; //output of each TMDS serializer!

    //three tmds_encoders (blue, green, red)
    //note green should have no control signal like red
    //the blue channel DOES carry the two sync signals:
    //  * control[0] = horizontal sync signal
    //  * control[1] = vertical sync signal

    tmds_encoder tmds_red(
        .clk(clk_pixel),
        .rst(sys_rst_pixel),
        .video_data(red),
        .control(2'b0),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[2])
    );
    tmds_encoder tmds_green(
        .clk(clk_pixel),
        .rst(sys_rst_pixel),
        .video_data(green),
        .control(2'b0),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[1])
    );
    tmds_encoder tmds_blue(
        .clk(clk_pixel),
        .rst(sys_rst_pixel),
        .video_data(blue),
        .control({v_sync_hdmi,h_sync_hdmi}),
        .video_enable(active_draw_hdmi),
        .tmds(tmds_10b[0])
    );

    //three tmds_serializers (blue, green, red):
    tmds_serializer red_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[2]),
        .tmds_out(tmds_signal[2])
    );
    tmds_serializer green_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[1]),
        .tmds_out(tmds_signal[1])
    );
    tmds_serializer blue_ser(
        .clk_pixel(clk_pixel),
        .clk_5x(clk_5x),
        .rst(sys_rst_pixel),
        .tmds_in(tmds_10b[0]),
        .tmds_out(tmds_signal[0])
    );

    //output buffers generating differential signals:
    //three for the r,g,b signals and one that is at the pixel clock rate
    //the HDMI receivers use recover logic coupled with the control signals asserted
    //during blanking and sync periods to synchronize their faster bit clocks off
    //of the slower pixel clock (so they can recover a clock of about 742.5 MHz from
    //the slower 74.25 MHz clock)
    OBUFDS OBUFDS_blue (.I(tmds_signal[0]), .O(hdmi_tx_p[0]), .OB(hdmi_tx_n[0]));
    OBUFDS OBUFDS_green(.I(tmds_signal[1]), .O(hdmi_tx_p[1]), .OB(hdmi_tx_n[1]));
    OBUFDS OBUFDS_red  (.I(tmds_signal[2]), .O(hdmi_tx_p[2]), .OB(hdmi_tx_n[2]));
    OBUFDS OBUFDS_clock(.I(clk_pixel), .O(hdmi_clk_p), .OB(hdmi_clk_n));

    assign rgb0[2] = ~clk_200mhz_locked;
    assign rgb0[1:0] = 0;
endmodule // top_level

`default_nettype wire
