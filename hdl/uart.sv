`default_nettype none

module uart_transmit
    #(  parameter INPUT_CLOCK_FREQ = 100000000,
        parameter BAUD_RATE = 460800)
    (
        input wire clk,
        input wire rst,
        input wire [7:0] din,
        input wire trigger,
        output logic busy,
        output logic dout
    );

localparam BAUD_BIT_PERIOD = int'($floor(INPUT_CLOCK_FREQ / BAUD_RATE));
localparam COUNTER_SIZE = $clog2(BAUD_BIT_PERIOD+1);

logic is_transmitting;
logic [8:0] data_transmitting;
logic [3:0] bits_transmitted;
logic [COUNTER_SIZE-1:0] counter;
always_ff @(posedge clk)begin
    if (rst) begin
        busy <= 0;
        dout <= 1;
        is_transmitting <= 0;
        bits_transmitted <= 0;
        counter <= 0;
    end else begin
        if (trigger) begin
            if (!is_transmitting) begin
                is_transmitting <= 1;
                dout <= 0;
                data_transmitting <= {1'b1, din};
                bits_transmitted <= 1;
                counter <= 0;
                busy <= 1;
            end
        end 
        if (is_transmitting) begin
            if (counter == BAUD_BIT_PERIOD-1) begin
                if (bits_transmitted == 10) begin // done
                    busy <= 0;
                    is_transmitting <= 0;
                end else begin
                    dout <= data_transmitting[0];
                    data_transmitting <= (data_transmitting >> 1);
                    bits_transmitted <= bits_transmitted + 1;
                end
                counter <= 0;
            end else begin
                counter <= counter + 1;
            end
        end
    end
end

endmodule


module uart_sampler
    #(
        parameter DATA_WIDTH = 128,
        parameter INPUT_CLOCK_FREQ = 100000000,
        parameter BAUD_RATE = 460800
    )
    (
        input wire clk, 
        input wire rst,
        input wire [DATA_WIDTH-1:0] din, 
        // whatever data we want to analyze, for example:
        // {GOOD_FRAME_COUNT, TOTAL_FRAME_COUNT, HIGH_TLAST_COUNT, TOTAL_TLAST_COUNT, SPI_SENT_DATA, SPI_RECEIVED_DATA}
        output logic dout
    );


    // send bytes of data out with UART, plus an extra byte for displaying a sample count for synchronization purposes

    localparam DATA_BYTES = (DATA_WIDTH + 7) / 8;
    localparam LOG_DATA_BYTES = $clog2(DATA_BYTES + 1);
    localparam DATA_WIDTH_PADDED = 8 * DATA_BYTES;

    typedef enum {
        IDLE,
        TRANSMITTING,
        WAIT // after setting trigger high, wait for transmit module to say its busy
    } uart_state;

    uart_state state;

    logic [7:0] din_byte;
    logic trigger;
    logic busy;

    logic [DATA_WIDTH_PADDED-1:0] din_padded;
    assign din_padded = din;

    logic [DATA_WIDTH_PADDED+7:0] data_transmitting;

    logic [LOG_DATA_BYTES-1:0] bytes_transmitted;

    logic [7:0] sample_counter;

    uart_transmit
    #(.INPUT_CLOCK_FREQ(INPUT_CLOCK_FREQ), .BAUD_RATE(BAUD_RATE))
    transmitter
    (
        .clk(clk),
        .rst(rst),
        .din(din_byte),
        .trigger(trigger),
        .busy(busy),
        .dout(dout)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            trigger <= 0;
            sample_counter <= 0;
        end else begin
            case (state)
                IDLE: begin
                    trigger <= 0;
                    if (!busy) begin
                        sample_counter <= sample_counter + 1;
                        state <= TRANSMITTING;
                        data_transmitting <= {din_padded, sample_counter};
                        bytes_transmitted <= 0;
                    end
                end
                TRANSMITTING: begin
                    if (!busy) begin
                        if (bytes_transmitted == DATA_BYTES + 1) begin
                            state <= IDLE;
                        end else begin
                            trigger <= 1;
                            bytes_transmitted <= bytes_transmitted + 1;
                            data_transmitting <= data_transmitting >> 8;
                            din_byte <= data_transmitting[7:0];
                            state <= WAIT;
                        end
                    end else begin
                        trigger <= 0;
                    end
                end
                WAIT: begin
                    trigger <= 0;
                    if (busy) begin
                        state <= TRANSMITTING;
                    end
                end
            endcase
        end
    end

    


endmodule

`default_nettype wire