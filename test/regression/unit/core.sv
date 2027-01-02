module unit_core;
    import core_eei::*;
    import core_corectrl::*;

`include "common.svh"

    logic push, space, ready1, wake, pop, issue, squash;
    RobIndex tag;
    RenamedInstruction ins, selected;
    core_issue_queue #(.ENTRY_COUNT(8), .INDEX_WIDTH(3)) iq(
        .clk, .rst, .flush(1'b0), .squash, .squash_head_idx(4'd14), .squash_idx(4'd15),
        .dispatch_valid(push), .dispatch_ready(space), .dispatch_data(ins),
        .dispatch_rs1_ready(ready1), .dispatch_rs2_ready(1'b1),
        .wakeup0_valid(wake), .wakeup0_pdst(6'd7),
        .wakeup1_valid(1'b0), .wakeup1_pdst('0), .wakeup2_valid(1'b0), .wakeup2_pdst('0),
        .wakeup3_valid(1'b0), .wakeup3_pdst('0),
        .issue_valid(issue), .issue_data(selected), .pop_valid(pop), .pop_rob_idx(tag),
        .oldest_valid(), .oldest_data());

    task automatic enqueue(input RobIndex idx, input bit available);
        ins.rob_idx = idx;
        ins.prs1 = 7;
        ready1 = available;
        push = 1;
        #1; assert (space);
        tick();
        push = 0;
    endtask

    task automatic queues;
        push = 0; ready1 = 0; wake = 0; pop = 0; squash = 0;
        tag = 0; ins = '0;
        reset();
        enqueue(1, 0);
        enqueue(2, 1);
        assert (issue && selected.rob_idx == 2);
        wake = 1; tick(); wake = 0;
        assert (issue && selected.rob_idx == 1);
        pop = 1; tag = 2; tick();
        assert (issue && selected.rob_idx == 1);
        tag = 1; tick(); pop = 0;
        assert (!issue);
        for (int i = 0; i < 8; i++) enqueue(i[3:0], 1);
        assert (!space && issue && selected.rob_idx == 0);
        tag = 0; pop = 1; push = 1; ins.rob_idx = 8;
        #1;
        if (space) tick();
        else begin
            tick(); pop = 0; enqueue(8, 1);
        end
        push = 0; pop = 1;
        for (int i = 1; i <= 8; i++) begin
            tag = i[3:0];
            assert (issue && selected.rob_idx == tag);
            tick();
        end
        pop = 0;
        assert (!issue);
        enqueue(14, 0);
        enqueue(0, 0);
        squash = 1; tick(); squash = 0;
        wake = 1; tick(); wake = 0;
        assert (issue && selected.rob_idx == 14);
        pop = 1; tag = 14; tick(); pop = 0;
        assert (!issue);
    endtask

    core_core_inst_if fetch();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN imem();
    core_inst_fetcher frontend(clk, rst, fetch, imem);

    localparam int FETCH_DELAY_LAT = 5;
    bit  fetch_pipe_v [0:FETCH_DELAY_LAT-1];
    Addr fetch_pipe_a [0:FETCH_DELAY_LAT-1];

    task automatic redirect(input bit split, accept);
        imem.ready = 0;
        imem.rvalid = 0;
        imem.rdata = 0;
        fetch.is_redirect = 0;
        fetch.pred_fetch_request = 0;
        fetch.next_pc = 0;
        fetch.redirect_fetch_pc = 0;
        fetch.rready = 0;
        reset();
        imem.ready = 1;
        fetch.rready = 1;
        tick();
        if (split) begin
            imem.rvalid = 1;
            imem.rdata = 64'h0013_0001_0001_0001;
            tick();
            imem.rvalid = 0;
            repeat (4) tick();
        end
        fetch.is_redirect = 1;
        fetch.pred_fetch_request = 1;
        fetch.next_pc = 'h2002;
        fetch.redirect_fetch_pc = 'h2002;
        imem.rvalid = 1;
        imem.ready = accept;
        #1; assert (imem.valid && imem.addr == 'h2000);
        tick();
        fetch.is_redirect = 0;
        fetch.pred_fetch_request = 0;
        imem.rvalid = 0;
        imem.ready = 1;
        if (!accept) begin
            #1; assert (imem.valid && imem.addr == 'h2000);
            tick();
        end
        imem.rvalid = 1;
        imem.rdata = 64'h0001_00a00513_0001;
        tick();
        imem.rvalid = 0;
        repeat (5) begin
            if (fetch.rvalid) break;
            tick();
        end
        assert (fetch.rvalid && fetch.raddr == 'h2002 && fetch.rdata == 'h00a00513 && !fetch.is_rvc);
        tick();
        assert (fetch.rvalid && fetch.raddr == 'h2006 && fetch.is_rvc);
    endtask

    // 遅延メモリ (レイテンシ5サイクル) に対する redirect の再現テスト
    // mode 0: 応答待ち中に is_redirect (ケース1)
    // mode 1: pred_fetch_request と EX訂正が同サイクル衝突 (ケース2)
    // mode 2: 通常フェッチ受理と同サイクルに EX訂正 (ケース3)
    task automatic redirect_delayed(input int mode);
        Addr     target_pc;
        logic [31:0] expected_inst;
        bit      got_inst;

        imem.ready = 0;
        imem.rvalid = 0;
        imem.rdata = 0;
        fetch.is_redirect = 0;
        fetch.pred_fetch_request = 0;
        fetch.next_pc = 0;
        fetch.redirect_fetch_pc = 0;
        fetch.rready = 1;
        for (int i = 0; i < FETCH_DELAY_LAT; i++) begin
            fetch_pipe_v[i] = 0;
            fetch_pipe_a[i] = 0;
        end
        reset();

        imem.ready = 1;
        if (mode == 0) begin
            target_pc = 'h2000;
            #1; assert (imem.valid && imem.addr == INITIAL_PC);
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 1; fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            for (int i = 0; i < FETCH_DELAY_LAT-1; i++) begin
                fetch_pipe_v[i] = fetch_pipe_v[i+1]; fetch_pipe_a[i] = fetch_pipe_a[i+1];
            end
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 0;
            tick();
            fetch.is_redirect = 1;
            fetch.next_pc = target_pc;
            for (int i = 0; i < FETCH_DELAY_LAT-1; i++) begin
                fetch_pipe_v[i] = fetch_pipe_v[i+1]; fetch_pipe_a[i] = fetch_pipe_a[i+1];
            end
            fetch_pipe_v[FETCH_DELAY_LAT-1] = imem.valid && imem.ready;
            fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
        end else if (mode == 1) begin
            target_pc = 'h4000;
            fetch.is_redirect = 1;
            fetch.pred_fetch_request = 1;
            fetch.redirect_fetch_pc = 'h3000;
            fetch.next_pc = target_pc;
            #1; assert (imem.valid && imem.ready && imem.addr == 'h3000);
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 1; fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
            fetch.pred_fetch_request = 0;
        end else begin
            target_pc = 'h5000;
            fetch.is_redirect = 1;
            fetch.next_pc = target_pc;
            #1; assert (imem.valid && imem.ready && imem.addr == INITIAL_PC);
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 1; fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
        end

        expected_inst = 32'h0000_0093 | ({16'b0, target_pc[15:12], 12'b0} << 8);
        got_inst = 0;

        for (int cyc = 0; cyc < 25; cyc++) begin
            imem.rvalid = fetch_pipe_v[0];
            imem.rdata  = fetch_pipe_v[0]
                ? {32'h0000_0013, (32'h0000_0093 | ({16'b0, fetch_pipe_a[0][15:12], 12'b0} << 8))}
                : 64'd0;
            #1;

            if (fetch.rvalid) begin
                assert (fetch.raddr == target_pc && fetch.rdata == expected_inst)
                    else $fatal(1, "FAIL mode %0d: got raddr=%h rdata=%h (expected raddr=%h rdata=%h)",
                                mode, fetch.raddr, fetch.rdata, target_pc, expected_inst);
                got_inst = 1;
                break;
            end

            begin
                bit  next_v = imem.valid && imem.ready;
                Addr next_a = imem.addr;
                for (int i = 0; i < FETCH_DELAY_LAT-1; i++) begin
                    fetch_pipe_v[i] = fetch_pipe_v[i+1];
                    fetch_pipe_a[i] = fetch_pipe_a[i+1];
                end
                fetch_pipe_v[FETCH_DELAY_LAT-1] = next_v;
                fetch_pipe_a[FETCH_DELAY_LAT-1] = next_a;
            end
            tick();
        end
        assert (got_inst) else $fatal(1, "FAIL mode %0d: timed out waiting for target inst", mode);
    endtask

    logic update, taken, prediction, learned;
    Addr pc;
    core_bimodal_predictor predictor(clk, rst, pc, prediction, learned, update, 64'd0, taken);
    task automatic bimodal;
        update = 0; taken = 0; pc = 0;
        reset();
        assert (!learned);
        update = 1; taken = 1;
        repeat (5) begin tick(); assert (prediction && learned); end
        taken = 0;
        tick(); assert (prediction);
        repeat (4) begin tick(); assert (!prediction); end
        taken = 1;
        tick(); assert (!prediction);
        tick(); assert (prediction);
        update = 0; pc = 2; #1; assert (!learned);
    endtask

    logic valid, ready, done;
    UIntX multiplier, result;
    core_muldivunit mdu(clk, rst, ready, valid, 3'b011, 1'b0, '1, multiplier, done, result);
    task automatic multiply(input UIntX b, input int latency);
        multiplier = b;
        valid = 1;
        #1; assert (ready);
        tick(); valid = 0;
        repeat (latency) begin assert (!done); tick(); end
        assert (done && result == (b == 0 ? 0 : b - 1));
        tick(); assert (!done);
    endtask

    initial begin
        Addr dbg = MMAP_RAM_BEGIN + 256;
        assert (get_device(dbg-1, dbg) == Device_RAM && get_device(dbg+8, dbg) == Device_RAM);
        for (int i = 0; i < 8; i++) assert (get_device(dbg+64'(i), dbg) == Device_DEBUG);
        queues(); $display("PASS 13 24 25 issue queue");
        redirect(1, 0); redirect(0, 0); redirect(0, 1);
        $display("PASS 32 33 fetch redirect");
        redirect_delayed(0); redirect_delayed(1); redirect_delayed(2);
        $display("PASS fetch delayed redirect (modes 0,1,2)");
        bimodal(); $display("PASS 36 bimodal");
        valid = 0; multiplier = 0; reset();
        multiply(0, 2); multiply(1, 3); multiply('hffff, 3);
        multiply('h10000, 4); multiply(64'h8000000000000000, 6); multiply('1, 6);
        $display("PASS 38 MULHU latency");
        $display("UNIT DONE");
        $finish;
    end
endmodule
