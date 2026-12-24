module OSC #(parameter FREQ_DIV = 100)(output bit OSCOUT);
    always #5 OSCOUT = ~OSCOUT;
endmodule

module tb;
    wire [7:0] led;
    console #(.ROM("led.hex")) dut (.led(led), .rx(1'b1), .tx());
    initial begin
        repeat (1000) @(negedge dut.clk);
        for (int i = 0; i <= 8; i++) begin
            if (led !== ~(8'h01 << (i % 8))) $fatal(1, "step %0d LED = %h", i, led);
            repeat (524288) @(negedge dut.clk);
        end
        $display("BeigeCore LED test passed");
        $finish;
    end
endmodule
