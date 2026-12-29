// Extra observations for directed guests, alongside the existing Konata trace.
bind core_top regression_monitor monitor();
module regression_monitor;
    always @(posedge core_top.clk) if (core_top.rst) begin
        if (core_top.d_membus.valid && core_top.d_membus.ready)
            $display("BUS %b %h", core_top.d_membus.wen, core_top.d_membus.addr);
        if (core_top.uart_tx_valid && core_top.uart_tx_ready)
            $display("TX %h", core_top.uart_tx_data);
        if (core_top.uart_rx_valid && core_top.uart_rx_ready)
            $display("RX %h", core_top.uart_rx_data);
        if (core_top.i_ram_membus.valid && !core_top.d_ram_membus.ready) $display("PORT_WAIT");
        if (core_top.c.rename_dst_fire) $display("RENAME %h", core_top.c.ids_pc);
        if (core_top.c.retry_load) $display("RETRY");
        if (core_top.c.load_pending && !core_top.c.load_at_head_saved)
            $display("EARLY %h", core_top.c.memu.req_addr);
        if (!core_top.c.memu_complete && core_top.c.memu_response_done)
            $display("KILL_LOAD");
        if (!core_top.c.mdu_complete && core_top.c.mdu_response_done)
            $display("KILL_DIV");
        if (core_top.c.alu_complete && core_top.c.alu_active_entry.ctrl.is_jump &&
            !core_top.c.alu_is_jalr && core_top.c.spec_branch_pending)
            $display("PENDING_JAL");
        if (core_top.c.dispatch_fire) begin
            $display("DISPATCH %h %b %d %d", core_top.c.ids_pc, core_top.c.ids_ctrl.is_rvc,
                     core_top.c.dispatch_data.pdst, core_top.c.csru_priv_mode);
            if (core_top.c.ids_is_spec_branch && core_top.c.spec_branch_pending)
                $fatal(1, "second unresolved branch");
            if (core_top.c.alu_write_valid &&
                core_top.c.dispatch_data.prs1 == core_top.c.alu_write_addr &&
                core_top.c.dispatch_data.prs2 == core_top.c.alu_write_addr)
                $display("BYPASS %h", core_top.c.ids_pc);
        end
        if (core_top.c.rob_rollback_restores_rd)
            $display("RESTORE %h %d", core_top.c.rob_rollback_data.addr, core_top.c.flist_wdata);
    end
    always @(negedge core_top.clk) begin
        if ($test$plusargs("overlap")) begin
            force core_top.c.rob_rollback_busy = 1;
            force core_top.c.rob_rollback_request = 1;
        end
        if ($test$plusargs("reject")) begin
            force core_top.c.flist_wvalid = 1;
            force core_top.c.flist_wready = 0;
        end
    end
endmodule
