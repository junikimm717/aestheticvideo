`timescale 1ns / 1ps
`default_nettype none

module sender_top_level(
        input wire          clk_100mhz,
        output logic [15:0] led,
        // camera bus
        input wire [7:0]    camera_d, // 8 parallel data wires
        output logic        cam_xclk, // XC driving camera
        input wire          cam_h_sync, // camera h_sync wire
        input wire          cam_v_sync, // camera v_sync wire
        input wire          cam_pclk, // camera pixel clock
        inout wire          i2c_scl, // i2c inout clock
        inout wire          i2c_sda, // i2c inout data
        input wire [15:0]   sw,
        input wire [3:0]    btn,
        output logic [2:0]  rgb0,
        output logic [2:0]  rgb1,
        // most important part of our controller!
        output logic [6:0]  send_d,
        input wire          send_ready, // backpressure from the receiver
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
        output wire         ddr3_odt //on-die termination (helps impedance match)
);

    // shut up those RGBs
    assign rgb1 = 0; //rgb0 used for camera status

    assign ss0_an = 4'b1111;
    assign ss1_an = 4'b1111;
    assign ss0_c = 7'h7F;
    assign ss1_c = 7'h7F;

    // Clock and Reset Signals
    logic          sys_rst_camera;
    logic          sys_rst_pixel;
    logic          sys_rst_controller;

    logic          clk_camera;
    logic          clk_pixel;
    logic          clk_5x;
    logic          clk_xc;

    logic clk_camera_locked;
    logic clk_pixel_locked;
    logic lab06_clk_locked;

    logic          clk_100_passthrough;

    // clocking wizards to generate the clock speeds we need for our different domains
    // clk_camera: 200MHz, fast enough to comfortably sample the cameera's PCLK (50MHz)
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
        .clk_camera(clk_camera),
        .clk_xc(clk_xc),
        .clk_passthrough(clk_100_passthrough),
        .clk_controller(clk_controller),
        .clk_ddr3(clk_ddr3),
        .clk_ddr3_90(clk_ddr3_90),
        .locked(lab06_clk_locked)
    );

    assign i_ref_clk = clk_camera;

    logic sender_clk;
    logic sender_clk_locked;

    pipeline_clk_wiz #(
        .MULT   (constants::PIPELINE_CLK_MULT),
        .DIV    (constants::PIPELINE_CLK_DIV),
        .OUT_DIV(constants::PIPELINE_CLK_OUT_DIV)
    ) sender_cw (
        .clk_in1     (clk_100_passthrough),
        .reset       (!lab06_clk_locked),
        .clk_pipeline(sender_clk),
        .locked      (sender_clk_locked)
    );

    (* mark_debug = "true" *) wire ddr3_clk_locked;

    assign ddr3_clk_locked = lab06_clk_locked;
    assign clk_camera_locked = lab06_clk_locked;

    // assign camera's xclk to pmod port: drive the operating clock of the camera!
    // this port also is specifically set to high drive by the XDC file.
    assign cam_xclk = clk_xc;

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

    // ** Handling input from the camera **

    // synchronizers to prevent metastability
    logic [7:0]     camera_d_buf [1:0];
    logic           cam_h_sync_buf [1:0];
    logic           cam_v_sync_buf [1:0];
    logic           cam_pclk_buf [1:0];

    logic           sys_rst_camera_buf [1:0];
    logic           sys_rst_pixel_buf [1:0];
    logic           sys_rst_controller_buf [1:0];

    always_ff @(posedge clk_pixel )begin
        sys_rst_pixel_buf <= {btn[0], sys_rst_pixel_buf[1]};
    end
    assign sys_rst_pixel = sys_rst_pixel_buf[0] || !clk_pixel_locked;

    // Just wire the send mode the same way as we would anything else.
    logic [1:0] send_mode_buf;
    logic       send_mode;
    always_ff @(posedge clk_pixel) begin
        send_mode_buf <= {sw[0], send_mode_buf[1]};
    end
    assign send_mode = send_mode_buf[0];

    always_ff @(posedge clk_controller )begin
        sys_rst_controller_buf <= {btn[0], sys_rst_controller_buf[1]};
    end
    assign sys_rst_controller = sys_rst_controller_buf[0] || !lab06_clk_locked;

    always_ff @(posedge clk_camera) begin
        camera_d_buf <= {camera_d, camera_d_buf[1]};
        cam_pclk_buf <= {cam_pclk, cam_pclk_buf[1]};
        cam_h_sync_buf <= {cam_h_sync, cam_h_sync_buf[1]};
        cam_v_sync_buf <= {cam_v_sync, cam_v_sync_buf[1]};
        sys_rst_camera_buf <= {btn[0], sys_rst_camera_buf[1]};
    end

    assign sys_rst_camera = sys_rst_camera_buf[0] || !clk_camera_locked;

    logic [10:0]    camera_h_count;
    logic [9:0]     camera_v_count;
    logic [15:0]    camera_pixel;
    logic           camera_valid;

    // hook it up to buffered inputs.
    pixel_reconstruct pixel_reconstruct_m(
        .clk(clk_camera),
        .rst(sys_rst_camera),
        .camera_pclk(cam_pclk_buf[0]),
        .camera_h_sync(cam_h_sync_buf[0]),
        .camera_v_sync(cam_v_sync_buf[0]),
        .camera_data(camera_d_buf[0]),
        .pixel_valid(camera_valid),
        .pixel_h_count(camera_h_count),
        .pixel_v_count(camera_v_count),
        .pixel_data(camera_pixel)
    );

    logic [15:0] frame_buff_dram; // data out of DRAM frame buffer

    // the high_definition_frame_buffer module does all of the
    // "top-level wiring" for the FIFOs, the stacker and unstacker
    // traffic generator, and the IP memory controller.
    // it needs:
    // 1. camera data input, to write to the frame buffer
    // 2. output connection to the HDMI output
    // 3. the wires that connect to our DRAM chip

    // frame buffer output, read back out of DRAM in the clk_pixel domain
    logic [127:0] chunk_out_data;
    logic         chunk_out_tvalid;
    logic         chunk_out_tlast;
    logic         chunk_out_tready;

    high_definition_frame_buffer highdef_fb(
        // Input data from camera/pixel reconstructor
        .clk_input      (clk_camera),
        .sys_rst_camera  (sys_rst_camera),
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

        .chunk_in_tdata  (128'b0),
        .chunk_in_tvalid (1'b0),
        .chunk_in_tlast  (1'b0),
        .chunk_in_tready (),
        .chunk_out_tdata (chunk_out_data),
        .chunk_out_tvalid(chunk_out_tvalid),
        .chunk_out_tlast (chunk_out_tlast),
        .chunk_out_tready(chunk_out_tready),
        .chunk_out_mode  (send_mode),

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

    // keep the display for debugging! Just use a fifo to do clock domain
    // crossing.
    logic [1:0] sys_rst_sender_buf;
    logic       sys_rst_sender;
    always_ff @(posedge sender_clk) begin
        sys_rst_sender_buf <= {btn[0], sys_rst_sender_buf[1]};
    end
    assign sys_rst_sender = sys_rst_sender_buf[0] || !sender_clk_locked;

    logic [127:0] chunk_data;
    logic         chunk_tvalid;
    logic         chunk_tlast;
    logic         chunk_tready;

    clockdomain_fifo #(
        .DEPTH(32),
        .PROGFULL_DEPTH(8)
    ) chunk_cdc (
        .sender_rst(sys_rst_pixel),
        .sender_clk(clk_pixel),
        .sender_axis_tvalid(chunk_out_tvalid),
        .sender_axis_tready(chunk_out_tready),
        .sender_axis_tdata(chunk_out_data),
        .sender_axis_tlast(chunk_out_tlast),
        .sender_axis_prog_full(),
    // ------------------^^^ CLK_PIXEL DOMAIN ^^^-----------------
    // ------------------ BEGIN SENDER PIPELINE -----------------
    // -----------------vvv SENDER_CLK DOMAIN vvv-----------------
        .receiver_clk(sender_clk),
        .receiver_axis_tvalid(chunk_tvalid),
        .receiver_axis_tready(chunk_tready),
        .receiver_axis_tdata(chunk_data),
        .receiver_axis_tlast(chunk_tlast),
        .receiver_axis_prog_empty()
    );

    logic [127:0] secret;
    logic [127:0] hash_secret;
    logic         secrets_valid;

    secret_loader secrets(
        .clk(sender_clk),
        .rst(sys_rst_sender),
        .secret(secret),
        .hash_secret(hash_secret),
        .valid(secrets_valid)
    );

    // Wait until keys are loaded (just to be safe)
    logic sys_rst_crypto;
    assign sys_rst_crypto = sys_rst_sender || !secrets_valid;

    logic         enc_valid;
    logic         enc_tlast;
    logic [127:0] enc_fin;
    logic [127:0] enc_ghash;
    logic [95:0]  enc_nonce;
    logic [31:0]  enc_counter;
    logic         ser_ready;

    // UPSTREAM: DRAM
    encryptor #(
        .NUM_F_BLOCKS(constants::NUM_F_BLOCKS_PER_SEQUENCE)
    ) encrypt (
        .clk(sender_clk),
        .rst(sys_rst_crypto),

        .up_data(chunk_data),
        .up_tlast(chunk_tlast),

        .secret(secret),
        .hash_secret(hash_secret),

        .up_valid(chunk_tvalid),
        .down_ready(ser_ready),
        .ready(chunk_tready),
        .valid(enc_valid),

        .fin(enc_fin),
        .ghash(enc_ghash),
        .nonce(enc_nonce),
        .counter(enc_counter),
        .tlast(enc_tlast)
    );

    logic         ser_valid;
    logic [127:0] ser_data;
    logic         ser_is_hash;
    logic         ser_tlast;
    logic         spi_ready;

`ifdef ECC
    logic encoder_ready;
    // UPSTREAM: encryptor
    // row => N F...F G
    encryption_serializer #(
        .NUM_F_BLOCKS(constants::NUM_F_BLOCKS_PER_SEQUENCE)
    ) serialize (
        .clk(sender_clk),
        .rst(sys_rst_crypto),

        .up_fin(enc_fin),
        .up_ghash(enc_ghash),
        .up_nonce(enc_nonce),
        .up_counter(enc_counter),
        .up_tlast(enc_tlast),

        .up_valid(enc_valid),
        .down_ready(encoder_ready),
        .ready(ser_ready),
        .valid(ser_valid),

        .data(ser_data),
        .is_hash(ser_is_hash),
        .tlast(ser_tlast)
    );
`else
    // UPSTREAM: encryptor
    // row => N F...F G
    encryption_serializer #(
        .NUM_F_BLOCKS(constants::NUM_F_BLOCKS_PER_SEQUENCE)
    ) serialize (
        .clk(sender_clk),
        .rst(sys_rst_crypto),

        .up_fin(enc_fin),
        .up_ghash(enc_ghash),
        .up_nonce(enc_nonce),
        .up_counter(enc_counter),
        .up_tlast(enc_tlast),

        .up_valid(enc_valid),
        .down_ready(spi_ready),
        .ready(ser_ready),
        .valid(ser_valid),

        .data(ser_data),
        .is_hash(ser_is_hash),
        .tlast(ser_tlast)
    );
`endif

    // TODO: wire ECC once we understand the error characteristics.

    // TODO: dclk period should be dynamically adjustable with switches
    localparam SPI_DCLK_PERIOD = 10;

    logic [constants::SPI_COPI_WIRES-1:0] spi_copi;
    logic                      spi_cs;
    logic                      spi_dclk;

    // convenience so we make sure our wires are *actually correct*!
    logic [129:0] spi_debug;
    // different values in each copi chunk, so that we can uniquely determine errors
    assign spi_debug = 130'b00001_00010_00011_00100_00101_00110_00111_01000_01001_01010_01011_01100_01101_01110_01111_10000_10001_10010_10011_10100_10101_10110_10111_11000_11001_11010;

    logic [129:0] spi_in;
    logic         spi_in_valid;
    logic   [2:0] spi_data_cycles; // half of a full dclk cycle, in clk100mhz cycles
    assign spi_in = sw[1] ? {ser_is_hash, ser_tlast, ser_data} : spi_debug;
    assign spi_in_valid = sw[1] ? ser_valid : 1'b1;
    assign spi_data_cycles = sw[4:2];

    // ensure no metastability
    logic [1:0] send_ready_buf;
    always_ff @(posedge sender_clk) begin
        send_ready_buf <= {send_ready, send_ready_buf[1]};
    end

`ifdef ECC
    logic [constants::ENCODED_MESSAGE_WIDTH-1:0] spi_in_encoded;
    
    logic encoder_valid;
    vt_block_encode #(
        .NUM_BLOCKS(constants::ECC_NUM_BLOCKS),
        .BLOCK_SIZE(constants::ECC_BLOCK_SIZE),
        .NUM_PARITY_BITS(constants::ECC_PARITY_BITS)
    ) encoder (
        .clk(sender_clk),
        .rst(sys_rst_crypto),
        .data_in(spi_in),
        .up_valid(spi_in_valid),
        .down_ready(spi_ready),
        .ready(encoder_ready),
        .valid(encoder_valid),
        .data_out(spi_in_encoded)
    );

    // UPSTREAM: serializer
    spi_con #(
        .DATA_WIDTH(constants::ENCODED_MESSAGE_WIDTH),
        .NUM_COPI_WIRES(constants::SPI_COPI_WIRES)
    ) spi_out (
        .clk(sender_clk),
        .rst(sys_rst_crypto),
        .data_in(spi_in_encoded),
        .data_in_valid(encoder_valid),
        .data_clk_period(spi_data_cycles),
        .receiver_ready(send_ready_buf[0] | sw[15]),
        .ready(spi_ready),
        .copi(spi_copi),
        .cs(spi_cs),
        .dclk(spi_dclk)
    );
`else
    // UPSTREAM: serializer
    spi_con #(
        .DATA_WIDTH(constants::MESSAGE_WIDTH),
        .NUM_COPI_WIRES(constants::SPI_COPI_WIRES)
    ) spi_out (
        .clk(sender_clk),
        .rst(sys_rst_crypto),
        .data_in(spi_in),
        .data_in_valid(spi_in_valid),
        .data_clk_period(spi_data_cycles),
        .receiver_ready(send_ready_buf[0] | sw[15]),
        .ready(spi_ready),
        .copi(spi_copi),
        .cs(spi_cs),
        .dclk(spi_dclk)
    );
`endif

    // Just register everything together so there aren't skibidi timing things.
    always_ff @(posedge sender_clk) begin
        send_d <= {spi_dclk, spi_cs, spi_copi};
    end

    // -----------------^^^ SENDER_CLK DOMAIN ^^^-----------------
    // ------------------- END SENDER PIPELINE ------------------

    // ---------------------------------------------
    // Display stuff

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

    // Nothing To Touch Down Here:
    // register writes to the camera

    // The OV5640 has an I2C bus connected to the board, which is used
    // for setting all the hardware settings (gain, white balance,
    // compression, image quality, etc) needed to start the camera up.
    // We've taken care of setting these all these values for you:
    // "rom.mem" holds a sequence of bytes to be sent over I2C to get
    // the camera up and running, and we've written a design that sends
    // them just after a reset completes.

    // If the camera is not giving data, press your reset button.

    logic  busy, bus_active;
    logic  cr_init_valid, cr_init_ready;

    logic request_config;

    localparam DELAY_CLOCK_CYCLES = 200_000_000 * 1;
    logic [$clog2(DELAY_CLOCK_CYCLES):0] count_delay;

    logic [1:0] camera_setup_btn_buf;

    always_ff @(posedge clk_camera) begin

        // synchronizer buffers for btn[2]
        camera_setup_btn_buf <= {btn[2], camera_setup_btn_buf[1]};

        // baby state machine; delay 1 second after button press, then inititate I2C command sequence
        if (sys_rst_camera) begin
            request_config <= 1'b0;
            cr_init_valid  <= 1'b0;
            count_delay <= 'b0;
        end else if (camera_setup_btn_buf[0]) begin // when btn[2] gets pressed
            request_config <= 1'b1;
            cr_init_valid  <= 1'b0;
            count_delay <= 'b0;
        end else if (request_config) begin
            if (count_delay >= DELAY_CLOCK_CYCLES) begin
                cr_init_valid  <= 1'b1;
                request_config <= 1'b0;
                count_delay <= 'b0;
            end else begin
                count_delay <= count_delay + 1;
            end
        end else if (cr_init_valid && cr_init_ready) begin
            cr_init_valid <= 1'b0;
            count_delay <= 'b0;
        end
    end

    logic [23:0] bram_dout;
    logic [7:0]  bram_addr;

    // ROM holding pre-built camera settings to send
    // Filename defining the commands we send to the camera on startup
    localparam CAMERA_SETTINGS_FILE = "rom.mem";
    xilinx_single_port_ram_read_first
    #(
        .RAM_WIDTH(24),
        .RAM_DEPTH(256),
        .RAM_PERFORMANCE("HIGH_PERFORMANCE"),
        .INIT_FILE(CAMERA_SETTINGS_FILE)
    ) registers
    (
        .addra(bram_addr),     // Address bus, width determined from RAM_DEPTH
        .dina(24'b0),          // RAM input data, width determined from RAM_WIDTH
        .clka(clk_camera),     // Clock
        .wea(1'b0),            // Write enable
        .ena(1'b1),            // RAM Enable, for additional power savings, disable port when not in use
        .rsta(sys_rst_camera), // Output reset (does not affect memory contents)
        .regcea(1'b1),         // Output register enable
        .douta(bram_dout)      // RAM output data, width determined from RAM_WIDTH
    );

    logic [23:0] registers_dout;
    logic [7:0]  registers_addr;
    assign registers_dout = bram_dout;
    assign bram_addr = registers_addr;

    logic       con_scl_i, con_scl_o, con_scl_t;
    logic       con_sda_i, con_sda_o, con_sda_t;

    // NOTE these also have pullup specified in the xdc file!
    // access our inouts properly as tri-state pins
    IOBUF IOBUF_scl (.I(con_scl_o), .IO(i2c_scl), .O(con_scl_i), .T(con_scl_t) );
    IOBUF IOBUF_sda (.I(con_sda_o), .IO(i2c_sda), .O(con_sda_i), .T(con_sda_t) );

    // provided module to send data BRAM -> I2C
    camera_registers crw
    (   .clk_in(clk_camera),
        .rst_in(sys_rst_camera),
        .init_valid(cr_init_valid),
        .init_ready(cr_init_ready),
        .scl_i(con_scl_i),
        .scl_o(con_scl_o),
        .scl_t(con_scl_t),
        .sda_i(con_sda_i),
        .sda_o(con_sda_o),
        .sda_t(con_sda_t),
        .bram_dout(registers_dout),
        .bram_addr(registers_addr)
    );
    // a handful of debug signals for writing to registers
    assign rgb0[0] = crw.bus_active;
    assign rgb0[2] = ~clk_camera_locked;
    assign rgb0[1] = 0;
    assign led[0] = cam_h_sync_buf[0];
    assign led[1] = cam_v_sync_buf[0];
    assign led[2] = cam_pclk_buf[0];
    assign led[3] = cr_init_valid;
    assign led[4] = cr_init_ready;
endmodule // top_level

`default_nettype wire
