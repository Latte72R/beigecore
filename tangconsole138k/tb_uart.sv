module tb_uart;
    // 10 time units per CPU clock. Model the PC independently of the RTL divider.
    localparam int BIT_TIME = (10 * 35000000 + 57600) / 115200;
    bit rx = 1;
    wire tx;
    console #(.ROM("uart.hex")) dut (.led(), .rx(rx), .tx(tx));

    int received = -1;
    bit rst, rx_ready, tx_valid;
    bit [7:0] tx_data;
    wire rx_valid, tx_ready, serial_tx;
    wire [7:0] rx_data;
    core_uart_serial #(.CLKS_PER_BIT(304)) serial (
        .clk(dut.clk), .rst, .rx, .rx_valid, .rx_ready, .rx_data,
        .tx(serial_tx), .tx_valid, .tx_ready, .tx_data
    );

    task automatic send(input byte data, input bit stop = 1);
        rx = 0;
        #BIT_TIME;
        for (int i = 0; i < 8; i++) begin
            rx = data[i];
            #BIT_TIME;
        end
        rx = stop;
        #BIT_TIME;
    endtask

    task automatic check_reply(input byte expected);
        @(negedge tx);
        #(BIT_TIME / 2);
        if (tx !== 0) $fatal(1, "Missing start bit");
        for (int i = 0; i < 8; i++) begin
            #BIT_TIME;
            if (tx !== expected[i]) $fatal(1, "Expected %h, wrong bit %d", expected, i);
        end
        #BIT_TIME;
        if (tx !== 1) $fatal(1, "Missing stop bit");
    endtask

    initial #60000000 $fatal(1, "UART timeout");

    initial begin
        check_reply(">");
        fork
            begin
                send("a");
                send("z");
                send("!");
            end
            begin
                check_reply("A");
                check_reply("Z");
                check_reply("!");
            end
        join
        fork
            begin
                for (int i = 0; i < 256; i++) send(i[7:0]);
            end
            begin
                for (int i = 0; i < 256; i++)
                    check_reply(i >= 97 && i <= 122 ? i[7:0] - 8'd32 : i[7:0]);
            end
        join
        $display("CPU UART test passed");

        @(negedge dut.clk);
        rst = 1;
        rx = 0;
        #200;
        rx = 1;
        #50000;
        if (rx_valid) $fatal(1, "Accepted short pulse");
        send(0, 0);
        rx = 1;
        #55000;
        if (rx_valid) $fatal(1, "Accepted bad stop or phantom byte");
        send(8'h55);
        send(8'haa);
        if (!rx_valid || rx_data !== 8'h55) $fatal(1, "Overwrote unread byte");
        rx_ready = 1;
        @(negedge dut.clk);
        for (int i = 0; i < 256; i++) send(i[7:0]);
        if (received != 256) $fatal(1, "Received %d bytes", received);

        for (int i = 0; i < 256; i++) begin
            @(negedge dut.clk);
            if (!tx_ready || !serial_tx) $fatal(1, "TX not idle");
            tx_valid = 1;
            tx_data = i[7:0];
            for (int b = 0; b < 10; b++) repeat (304) begin
                @(negedge dut.clk);
                tx_valid = 0;
                if (tx_ready || serial_tx !== (b == 0 ? 1'b0 : b == 9 ? 1'b1 : tx_data[b-1]))
                    $fatal(1, "TX %h bit %d", tx_data, b);
            end
        end
        $display("UART serial TX/RX test passed");
        $finish;
    end

    always @(posedge dut.clk) begin
        if (rx_ready && rx_valid) begin
            if (rx_data !== (received == -1 ? 8'h55 : received[7:0]))
                $fatal(1, "RX byte %d got %h", received, rx_data);
            received++;
        end
    end
endmodule
