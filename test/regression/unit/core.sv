module unit_core;
    import core_eei::*;
    import core_corectrl::*;

`include "common.svh"

    core_core_data_if req();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN bus();
    core_amounit amo(clk, rst, req, bus);

    task automatic amoadd(input int read_wait, write_wait);
        req.valid = 0;
        req.is_amo = 0;
        req.amoop = AMOOp_ADD;
        req.funct3 = 0;
        req.addr = 0;
        req.wdata = 0;
        req.wmask = 0;
        bus.ready = 0;
        bus.rvalid = 0;
        bus.rdata = 0;
        reset();
        req.valid = 1;
        req.is_amo = 1;
        req.amoop = AMOOp_ADD;
        req.funct3 = 3;
        req.addr = 'h8000;
        req.wdata = 3;
        req.wmask = '1;
        bus.ready = 1;
        #1; assert (req.ready && bus.valid && !bus.wen && bus.addr == req.addr);
        tick();
        req.valid = 0;
        repeat (read_wait) begin
            #1; assert (!bus.valid && !req.rvalid);
            tick();
        end
        bus.rvalid = 1;
        bus.rdata = 7;
        bus.ready = write_wait == 0;
        #1; assert (!bus.valid && !req.rvalid);
        tick();
        bus.rvalid = 0;
        bus.rdata = 0;
        for (int i = 0; i <= write_wait; i++) begin
            bus.ready = i == write_wait;
            #1; assert (bus.valid && bus.wen && bus.addr == req.addr &&
                        bus.wdata == 10 && bus.wmask == '1 && !req.rvalid);
            tick();
        end
        #1; assert (!bus.valid && !req.rvalid);
        tick();
        bus.rvalid = 1;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 7);
        tick();
        bus.rvalid = 0;
        #1; assert (!bus.valid && !req.rvalid);
    endtask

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

        // 各モードの初期状態と redirect を与える
        imem.ready = 1;
        if (mode == 0) begin
            target_pc = 'h2000;
            // サイクル0: 初期PC (0x1000) が受理される
            #1; assert (imem.valid && imem.addr == INITIAL_PC);
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 1; fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            // サイクル1: 応答待ち
            for (int i = 0; i < FETCH_DELAY_LAT-1; i++) begin
                fetch_pipe_v[i] = fetch_pipe_v[i+1]; fetch_pipe_a[i] = fetch_pipe_a[i+1];
            end
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 0;
            tick();
            // サイクル2: 応答待ち中に EX訂正 redirect (0x2000)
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
            // サイクル0: pred_fetch_request (0x3000) と EX訂正 (0x4000) が同時衝突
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
            // サイクル0: 通常フェッチ (0x1000) 受理と同サイクルに EX訂正 (0x5000)
            fetch.is_redirect = 1;
            fetch.next_pc = target_pc;
            #1; assert (imem.valid && imem.ready && imem.addr == INITIAL_PC);
            fetch_pipe_v[FETCH_DELAY_LAT-1] = 1; fetch_pipe_a[FETCH_DELAY_LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
        end

        // 期待する命令: 下位32bit = addi x1, x0, (target_pc[15:12]) -> 0x00X00093
        expected_inst = 32'h0000_0093 | ({16'b0, target_pc[15:12], 12'b0} << 8);
        got_inst = 0;

        for (int cyc = 0; cyc < 25; cyc++) begin
            // パイプライン先頭から応答を返す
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

            // 新しい要求が受理されたか確認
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

    core_aclint_if irq();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN timer();
    core_aclint_memory aclint(clk, rst, timer, irq);
    logic csr_valid, intr_pending, intr_accept, trap;
    logic [11:0] csr;
    UIntX data, vector;
    InstCtrl ctrl;
    core_csrunit csru(.clk, .rst, .valid(csr_valid), .pc('h8000), .inst_bits('0),
        .ctrl, .expt_info('0), .csr_addr(csr), .rs1_areg(5'd1), .rs1_data(data),
        .intr_pending, .intr_accept, .intr_pc('h8002),
        .rdata(), .mode(), .raise_trap(trap), .trap_vector(vector),
        .trap_return(), .minstret('0), .led(), .aclint(irq));

    task automatic check_msip(input bit expected);
        timer.wen = 0;
        tick();
        assert (irq.msip == expected && timer.rvalid && timer.rdata == 64'(expected));
        timer.wen = 1;
    endtask

    task automatic interrupts(input bit vector_mode);
        timer.valid = 0; timer.wen = 0; timer.addr = 0; timer.wdata = 0; timer.wmask = 0;
        csr_valid = 0; intr_accept = 0; csr = 0; data = 0; ctrl = '0;
        reset();
        timer.valid = 1; timer.wen = 1; timer.wmask = '1;
        timer.addr = MMAP_ACLINT_MTIMECMP; timer.wdata = 3;
        tick(); timer.valid = 0;
        tick(); assert (!irq.mtip);
        tick(); assert (irq.mtip);
        tick(); assert (irq.mtip);
        timer.valid = 1; timer.wdata = 100; tick(); assert (!irq.mtip);
        timer.addr = 'hbff8; timer.wen = 0; tick();
        assert (timer.rvalid && timer.rdata == 5);
        timer.wen = 1;
        timer.addr = MMAP_ACLINT_MSIP; timer.wdata = 1; tick(); check_msip(1);
        timer.wmask = 'hfe; timer.wdata = 0; tick(); check_msip(1);
        timer.wmask = '1; tick(); check_msip(0);
        timer.wdata = 1; tick(); timer.valid = 0;
        csr_valid = 1; ctrl.is_csr = 1; ctrl.funct3 = 1;
        csr = 'h305; data = vector_mode ? 'h4001 : 'h4000; tick();
        csr = 'h304; data = 8; tick(); assert (!intr_pending && !trap);
        csr = 'h300; tick();
        csr_valid = 0; ctrl = '0; #1; assert (intr_pending && !trap);
        intr_accept = 1; #1;
        assert (trap && vector == (vector_mode ? 'h400c : 'h4000));
        tick(); assert (csru.mcause == 64'h8000000000000003);
        assert (csru.mepc == 'h8002 && !intr_pending && !trap);
        intr_accept = 0;
    endtask

    initial begin
        int delays[3] = '{0, 1, 5};
        Addr dbg = MMAP_RAM_BEGIN + 256;
        foreach (delays[i]) foreach (delays[j]) amoadd(delays[i], delays[j]);
        $display("PASS 04 AMO handshakes");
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
        interrupts(0); interrupts(1);
        $display("PASS 41 42 43 ACLINT and interrupt vectors");
        $display("UNIT DONE");
        $finish;
    end
endmodule
