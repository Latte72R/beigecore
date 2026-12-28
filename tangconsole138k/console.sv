module console #(parameter string ROM = "Z:/home/latte/beigecore/tangconsole138k/uart.hex")
    (output wire [7:0] led, input wire rx, output wire tx);
    wire clk;
    OSC #(.FREQ_DIV(6)) osc_inst (.OSCOUT(clk));

    logic [7:0] reset_n = 0;
    always_ff @(posedge clk)
        reset_n <= {reset_n[6:0], 1'b1};

    wire [63:0] csr_led;
    assign led = ~csr_led[7:0]; // PMOD-LEDx8 is active low.

    wire rx_valid, rx_ready, tx_valid, tx_ready;
    wire [7:0] rx_data, tx_data;
    core_uart_serial #(.CLKS_PER_BIT(304)) serial (
        .clk(clk), .rst(reset_n[7]), .rx(rx), .tx(tx),
        .rx_valid(rx_valid), .rx_ready(rx_ready), .rx_data(rx_data),
        .tx_valid(tx_valid), .tx_ready(tx_ready), .tx_data(tx_data)
    );

    core_top #(
        .RAM_FILEPATH_IS_ENV(0), .RAM_FILEPATH(""),
        .ROM_FILEPATH_IS_ENV(0), .ROM_FILEPATH(ROM)
    ) soc (
        .clk(clk), .rst(reset_n[7]), .led(csr_led),
        .MMAP_DBG_ADDR('0), .poweroff(),
        .uart_rx_valid(rx_valid), .uart_rx_data(rx_data), .uart_rx_ready(rx_ready),
        .uart_tx_valid(tx_valid), .uart_tx_data(tx_data), .uart_tx_ready(tx_ready)
    );
endmodule
