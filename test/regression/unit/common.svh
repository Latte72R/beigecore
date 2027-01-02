    logic clk = 0;
    logic rst = 1;

    task automatic tick;
        #1; clk = 1; #1; clk = 0; #1;
    endtask

    task automatic reset;
        rst = 0; tick(); rst = 1; #1;
    endtask
