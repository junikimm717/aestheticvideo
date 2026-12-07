`default_nettype none

module spi_con 
    #(
        parameter DATA_WIDTH = 200, // TODO: change to however many bits the ECC's output is
        parameter NUM_COPI_WIRES = 5,
        parameter CS_SETUP = 3,
        parameter CS_HOLD = 3
    )
    (
        input wire clk,
        input wire rst,
        input wire [DATA_WIDTH-1:0] data_in,
        input wire [2:0] data_clk_period,
        input wire data_in_valid,
        input wire receiver_ready,

        output logic ready,
        output logic [NUM_COPI_WIRES-1:0] copi,
        output logic cs,
        output logic dclk
    );


    localparam TOTAL_TRANSACTIONS = (DATA_WIDTH + NUM_COPI_WIRES - 1) / NUM_COPI_WIRES;
    localparam DATA_WIDTH_PADDED = NUM_COPI_WIRES * TOTAL_TRANSACTIONS;
    localparam COUNTER_WIDTH = 5;
    localparam LOG_TOTAL_TRANSACTIONS = $clog2(TOTAL_TRANSACTIONS+1);
    localparam COOLDOWN_WIDTH = $clog2(CS_SETUP+CS_HOLD+1);


    logic is_transmitting;
    logic [DATA_WIDTH_PADDED-1:0] data_transmitting;
    logic [COUNTER_WIDTH-1:0] counter;
    logic [LOG_TOTAL_TRANSACTIONS-1:0] num_transactions;
    logic [3:0] cur_data_cycles; 
    logic [COOLDOWN_WIDTH-1:0] cooldown;

    assign dclk = (counter > {1'b0, cur_data_cycles});
    assign ready = (!is_transmitting) & receiver_ready & (cooldown == 0);

    always_ff @(posedge clk) begin
        if (rst) begin
            copi <= 0;
            cs <= 1;
            is_transmitting <= 0;
            num_transactions <= 0;
            counter <= 0;
            cur_data_cycles <= data_clk_period + 1;
            cooldown <= 0;
        end else begin
            if (cooldown > 0) begin
                cooldown <= cooldown - 1;
                if (cooldown == CS_SETUP+1) begin
                    cs <= 1;
                end
            end else if (data_in_valid && ready) begin
                data_transmitting <= data_in[DATA_WIDTH-1:NUM_COPI_WIRES];
                copi <= data_in[NUM_COPI_WIRES-1:0];
                counter <= counter + 1;
                cs <= 0;
                is_transmitting <= 1;
                num_transactions <= 0;
            end else if (is_transmitting) begin
                if (counter == cur_data_cycles) begin // rising edge of dclk
                    counter <= counter + 1;
                    num_transactions <= num_transactions + 1;
                end else if (counter == 2*cur_data_cycles) begin // falling edge of dclk
                    if (num_transactions == TOTAL_TRANSACTIONS) begin // done
                        counter <= 0;
                        is_transmitting <= 0;
                        cooldown <= CS_SETUP + CS_HOLD;
                    end else begin
                        counter <= 1;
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


module spi_per
    #(
        parameter DATA_WIDTH = 200, // TODO: change to however many bits the ECC's output is
        parameter NUM_COPI_WIRES = 5
    )
    (
        input wire clk,
        input wire rst,
        input wire cs, // serves as up_valid
        input wire [NUM_COPI_WIRES-1:0] copi,
        input wire dclk,
        input wire down_ready,

        output logic data_out_valid,
        output logic [DATA_WIDTH-1:0] data_out,
        output logic ready

    );

    localparam TOTAL_TRANSACTIONS = (DATA_WIDTH + NUM_COPI_WIRES - 1) / NUM_COPI_WIRES;
    localparam LOG_TOTAL_TRANSACTIONS = $clog2(TOTAL_TRANSACTIONS+100);
    localparam DATA_WIDTH_PADDED = NUM_COPI_WIRES * TOTAL_TRANSACTIONS;

    typedef enum {IDLE, RECEIVING, SEND} receiver_state;
    receiver_state state;

    logic [LOG_TOTAL_TRANSACTIONS-1:0] num_transactions;
    logic last_dclk;
    logic [DATA_WIDTH_PADDED-1:0] data_out_padded;

    assign ready = (state == IDLE) && down_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            data_out_valid <= 0;
        end else begin
            case (state)
                IDLE: begin
                    data_out_valid <= 0;
                    if (cs == 0) begin
                        state <= RECEIVING;
                        last_dclk <= dclk;
                        if (dclk == 1) begin // first rising edge arrived in the same cycle as we saw cs low
                            data_out_padded <= {copi, data_out_padded[DATA_WIDTH_PADDED-1:NUM_COPI_WIRES]};
                            num_transactions <= 1;
                        end else begin
                            data_out_padded <= 0;
                            num_transactions <= 0;
                        end
                    end else begin
                        last_dclk <= 0;
                        data_out_padded <= 0;
                        num_transactions <= 0;
                    end
                end
                RECEIVING: begin
                    last_dclk <= dclk;
                    data_out_valid <= 0;
                    if (dclk == 1 && last_dclk == 0) begin // rising edge
                        data_out_padded <= {copi, data_out_padded[DATA_WIDTH_PADDED-1:NUM_COPI_WIRES]};
                        num_transactions <= num_transactions + 1;
                    end 
                    if (cs == 1) begin
                        if (num_transactions != 0) begin
                            state <= SEND;
                        end else begin
                            state <= IDLE;
                        end
                    end
                end
                SEND: begin
                    data_out <= data_out_padded[DATA_WIDTH-1:0];
                    data_out_valid <= 1;
                    state <= IDLE;
                end
            endcase
        end

    end

endmodule
`default_nettype wire
