`default_nettype none

module spi_con 
    #(
        parameter DATA_WIDTH = 200, // TODO: change to however many bits the ECC's output is
        parameter NUM_COPI_WIRES = 5,
        parameter DATA_CLK_PERIOD = 10
    )
    (
        input wire clk,
        input wire rst,
        input wire [DATA_WIDTH-1:0] data_in,
        input wire data_in_valid,
        input wire receiver_ready,

        output logic ready,
        output logic [NUM_COPI_WIRES-1:0] copi,
        output logic cs,
        output logic dclk
    );


    localparam DATA_CYCLES = int'($ceil(DATA_CLK_PERIOD / 2));
    localparam TOTAL_TRANSACTIONS = int'($ceil(DATA_WIDTH / NUM_COPI_WIRES));
    localparam DATA_WIDTH_PADDED = NUM_COPI_WIRES * TOTAL_TRANSACTIONS;
    localparam COUNTER_WIDTH = $clog2(2*DATA_CYCLES+1);
    localparam LOG_NUM_TRANSACTIONS = $clog2(TOTAL_TRANSACTIONS+1);


    logic is_transmitting;
    logic [DATA_WIDTH_PADDED-1:0] data_transmitting;
    logic [COUNTER_WIDTH-1:0] counter;
    logic [LOG_NUM_TRANSACTIONS-1:0] num_transactions;

    assign dclk = (counter > DATA_CYCLES);
    assign ready = (!is_transmitting) & receiver_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            copi <= 0;
            cs <= 1;
            is_transmitting <= 0;
            num_transactions <= 0;
            counter <= 0;
        end else begin
            if (data_in_valid && ready) begin
                data_transmitting <= data_in[DATA_WIDTH-1:NUM_COPI_WIRES];
                copi <= data_in[NUM_COPI_WIRES-1:0];
                counter <= counter + 1;
                cs <= 0;
                is_transmitting <= 1;
                num_transactions <= 0;
            end else if (is_transmitting) begin
                if (counter == DATA_CYCLES) begin // rising edge of dclk
                    counter <= counter + 1;
                    num_transactions <= num_transactions + 1;
                end else if (counter == 2*DATA_CYCLES) begin // falling edge of dclk
                    counter <= 1;
                    if (num_transactions == TOTAL_TRANSACTIONS) begin // done
                        cs <= 1;
                        is_transmitting <= 0;
                    end else begin
                        copi <= data_transmitting[NUM_COPI_WIRES-1:0];
                        data_transmitting <= data_transmitting[DATA_WIDTH-1:NUM_COPI_WIRES];
                    end
                end else begin
                    counter <= counter + 1;
                end
            end
        end
    end
endmodule


module spi_rec
    #(
        parameter DATA_WIDTH = 200, // TODO: change to however many bits the ECC's output is
        parameter NUM_COPI_WIRES = 5,
        parameter DATA_CLK_PERIOD = 10
    )
    (
        input wire clk,
        input wire rst,
        input wire cs,
        input wire [NUM_COPI_WIRES-1:0] copi,
        input wire dclk,

        output logic data_out_valid,
        output logic [DATA_WIDTH-1:0] data_out,
        output logic ready

    );

endmodule
`default_nettype wire