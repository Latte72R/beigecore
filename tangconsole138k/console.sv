module console #(parameter string ROM = "Z:/home/latte/beigecore/tangconsole138k/led.hex")
    (output wire [7:0] led);
    wire clk;
    OSC #(.FREQ_DIV(100)) osc_inst (.OSCOUT(clk));

    logic [7:0] reset_n = 0;
    always_ff @(posedge clk)
        reset_n <= {reset_n[6:0], 1'b1};

    wire [63:0] csr_led;
    assign led = ~csr_led[7:0]; // PMOD-LEDx8 is active low.

    core_top #(
        .RAM_FILEPATH_IS_ENV(0), .RAM_FILEPATH(""),
        .ROM_FILEPATH_IS_ENV(0), .ROM_FILEPATH(ROM)
    ) soc (
        .clk(clk), .rst(reset_n[7]), .led(csr_led),
        .MMAP_DBG_ADDR('0), .poweroff(),
        .uart_rx_valid(1'b0), .uart_rx_data('0), .uart_rx_ready(),
        .uart_tx_valid(), .uart_tx_data(), .uart_tx_ready(1'b1)
    );
endmodule
