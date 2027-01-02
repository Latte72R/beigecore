module unit;
    import core_eei::*;
    import core_corectrl::*;
    logic clk, rst;
    task automatic tick;
        #1; clk = 1; #1; clk = 0; #1;
    endtask

    task automatic reset;
        rst = 0; tick(); rst = 1; #1;
    endtask

    core_core_data_if req();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN bus();
    core_amounit amo(clk, rst, req, bus);

    task automatic amoadd(input int read_wait, write_wait);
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
    task automatic redirect(input bit split, accept);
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
        localparam int LAT = 5;
        bit      pipe_v [0:LAT-1];
        Addr     pipe_a [0:LAT-1];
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
        for (int i = 0; i < LAT; i++) begin
            pipe_v[i] = 0;
            pipe_a[i] = 0;
        end
        reset();

        // 各モードの初期状態と redirect を与える
        imem.ready = 1;
        if (mode == 0) begin
            target_pc = 'h2000;
            // サイクル0: 初期PC (0x1000) が受理される
            #1; assert (imem.valid && imem.addr == INITIAL_PC);
            pipe_v[LAT-1] = 1; pipe_a[LAT-1] = imem.addr;
            tick();
            // サイクル1: 応答待ち
            for (int i = 0; i < LAT-1; i++) begin pipe_v[i] = pipe_v[i+1]; pipe_a[i] = pipe_a[i+1]; end
            pipe_v[LAT-1] = 0;
            tick();
            // サイクル2: 応答待ち中に EX訂正 redirect (0x2000)
            fetch.is_redirect = 1;
            fetch.next_pc = target_pc;
            for (int i = 0; i < LAT-1; i++) begin pipe_v[i] = pipe_v[i+1]; pipe_a[i] = pipe_a[i+1]; end
            pipe_v[LAT-1] = imem.valid && imem.ready;
            pipe_a[LAT-1] = imem.addr;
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
            pipe_v[LAT-1] = 1; pipe_a[LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
            fetch.pred_fetch_request = 0;
        end else begin
            target_pc = 'h5000;
            // サイクル0: 通常フェッチ (0x1000) 受理と同サイクルに EX訂正 (0x5000)
            fetch.is_redirect = 1;
            fetch.next_pc = target_pc;
            #1; assert (imem.valid && imem.ready && imem.addr == INITIAL_PC);
            pipe_v[LAT-1] = 1; pipe_a[LAT-1] = imem.addr;
            tick();
            fetch.is_redirect = 0;
        end

        // 期待する命令: 下位32bit = addi x1, x0, (target_pc[15:12]) -> 0x00X00093
        expected_inst = 32'h0000_0093 | ({16'b0, target_pc[15:12], 12'b0} << 8);
        got_inst = 0;

        for (int cyc = 0; cyc < 25; cyc++) begin
            // パイプライン先頭から応答を返す
            imem.rvalid = pipe_v[0];
            imem.rdata  = pipe_v[0] ? {32'h0000_0013, (32'h0000_0093 | ({16'b0, pipe_a[0][15:12], 12'b0} << 8))} : 64'd0;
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
                for (int i = 0; i < LAT-1; i++) begin
                    pipe_v[i] = pipe_v[i+1];
                    pipe_a[i] = pipe_a[i+1];
                end
                pipe_v[LAT-1] = next_v;
                pipe_a[LAT-1] = next_a;
            end
            tick();
        end
        assert (got_inst) else $fatal(1, "FAIL mode %0d: timed out waiting for target inst", mode);
    endtask

    logic update, taken, prediction, learned;
    Addr pc;
    core_bimodal_predictor predictor(clk, rst, pc, prediction, learned, update, 64'd0, taken);
    task automatic bimodal;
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

    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_i();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_d();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_out();
    core_membus_arbiter arbiter(clk, rst, arb_i, arb_d, arb_out);

    task automatic arbiter_test;
        logic [63:0] mem [0:15];
        bit          out_busy;
        int          ready_wait;
        int          resp_cnt;
        logic [63:0] resp_data;

        // 1サイクル進める下流スレーブ付きステップヘルパー
        // 下流は ready を 2 サイクル待たせてから受理し、3 サイクル後に rvalid を返す
        for (int i = 0; i < 16; i++) mem[i] = 64'd0;
        arb_i.valid = 0; arb_i.addr = 0; arb_i.wen = 0; arb_i.wdata = 0; arb_i.wmask = 0;
        arb_d.valid = 0; arb_d.addr = 0; arb_d.wen = 0; arb_d.wdata = 0; arb_d.wmask = 0;
        arb_out.ready = 0; arb_out.rvalid = 0; arb_out.rdata = 0;
        out_busy = 0; ready_wait = 0; resp_cnt = 0; resp_data = 0;
        reset();

        // 共通のシミュレーションステップ（最大 max_cyc サイクル回し、I/D の期待完了を待つ）
        // Scenario 1a: D Write 0x10 = 64'h11223344_55667788 (wmask=ff)
        begin
            bit d_sent = 0, d_done = 0;
            arb_d.valid = 1; arb_d.addr = 'h10; arb_d.wen = 1;
            arb_d.wdata = 64'h1122_3344_5566_7788; arb_d.wmask = 8'hff;
            for (int cyc = 0; cyc < 30 && !d_done; cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!arb_i.rvalid) else $fatal(1, "FAIL arbiter S1a: unexpected I rvalid");
                if (out_busy && !arb_out.rvalid)
                    assert (!arb_out.valid) else $fatal(1, "FAIL arbiter S1a: out_membus.valid while busy");
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_d.rvalid) d_done = 1;
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    if (arb_out.wen) begin
                        for (int b = 0; b < 8; b++)
                            if (arb_out.wmask[b]) mem[idx][b*8 +: 8] = arb_out.wdata[b*8 +: 8];
                        resp_data = 64'd0;
                    end else begin
                        resp_data = mem[idx];
                    end
                    out_busy = 1; resp_cnt = 3; ready_wait = 2;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0;
                    else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) begin
                    ready_wait--;
                end
                tick();
                if (d_sent) arb_d.valid = 0;
            end
            assert (d_done) else $fatal(1, "FAIL arbiter S1a: D write timed out");
        end

        // Scenario 1b: D Partial Write 0x10 下位2バイト = aabb (wmask=03) -> Read 検証
        begin
            bit d_sent = 0, d_done = 0;
            arb_d.valid = 1; arb_d.addr = 'h10; arb_d.wen = 1;
            arb_d.wdata = 64'h0000_0000_0000_aabb; arb_d.wmask = 8'h03;
            for (int cyc = 0; cyc < 30 && !d_done; cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!arb_i.rvalid) else $fatal(1, "FAIL arbiter S1b: unexpected I rvalid");
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_d.rvalid) d_done = 1;
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    if (arb_out.wen) begin
                        for (int b = 0; b < 8; b++)
                            if (arb_out.wmask[b]) mem[idx][b*8 +: 8] = arb_out.wdata[b*8 +: 8];
                        resp_data = 64'd0;
                    end else resp_data = mem[idx];
                    out_busy = 1; resp_cnt = 2; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (d_sent) arb_d.valid = 0;
            end
            assert (d_done) else $fatal(1, "FAIL arbiter S1b: D partial write timed out");
        end

        // Scenario 2: I 単体 Read 0x10 -> 64'h11223344_5566aabb
        begin
            bit i_sent = 0, i_done = 0;
            logic [63:0] got = 0;
            arb_i.valid = 1; arb_i.addr = 'h10; arb_i.wen = 0;
            for (int cyc = 0; cyc < 30 && !i_done; cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!arb_d.rvalid) else $fatal(1, "FAIL arbiter S2: unexpected D rvalid");
                if (arb_i.valid && arb_i.ready) i_sent = 1;
                if (arb_i.rvalid) begin i_done = 1; got = arb_i.rdata; end
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    resp_data = mem[idx];
                    out_busy = 1; resp_cnt = 2; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (i_sent) arb_i.valid = 0;
            end
            assert (i_done && got == 64'h1122_3344_5566_aabb)
                else $fatal(1, "FAIL arbiter S2: I read got=%h", got);
        end

        // Scenario 3: I (Read 0x10) と D (Write 0x20 = cafe_babe_dead_beef) の同時要求
        begin
            bit i_sent = 0, d_sent = 0, i_done = 0, d_done = 0;
            logic [63:0] got_i = 0;
            arb_i.valid = 1; arb_i.addr = 'h10; arb_i.wen = 0;
            arb_d.valid = 1; arb_d.addr = 'h20; arb_d.wen = 1;
            arb_d.wdata = 64'hcafe_babe_dead_beef; arb_d.wmask = 8'hff;
            for (int cyc = 0; cyc < 50 && !(i_done && d_done); cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!(arb_i.rvalid && arb_d.rvalid))
                    else $fatal(1, "FAIL arbiter S3: both I and D rvalid at same cycle");
                if (out_busy && !arb_out.rvalid)
                    assert (!arb_out.valid) else $fatal(1, "FAIL arbiter S3: out_membus.valid while busy");
                if (arb_i.valid && arb_i.ready) i_sent = 1;
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_i.rvalid) begin
                    assert (!i_done) else $fatal(1, "FAIL arbiter S3: duplicate I rvalid");
                    i_done = 1; got_i = arb_i.rdata;
                end
                if (arb_d.rvalid) begin
                    assert (!d_done) else $fatal(1, "FAIL arbiter S3: duplicate D rvalid");
                    d_done = 1;
                end
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    if (arb_out.wen) begin
                        for (int b = 0; b < 8; b++)
                            if (arb_out.wmask[b]) mem[idx][b*8 +: 8] = arb_out.wdata[b*8 +: 8];
                        resp_data = 64'd0;
                    end else resp_data = mem[idx];
                    out_busy = 1; resp_cnt = 2; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (i_sent) arb_i.valid = 0;
                if (d_sent) arb_d.valid = 0;
            end
            assert (i_done && d_done && got_i == 64'h1122_3344_5566_aabb && mem[4] == 64'hcafe_babe_dead_beef)
                else $fatal(1, "FAIL arbiter S3: i_done=%0d d_done=%0d got_i=%h mem[4]=%h",
                            i_done, d_done, got_i, mem[4]);
        end

        // Scenario 4: I (Read 0x20) 処理中に、遅れて D (Read 0x10) が到着
        begin
            bit i_sent = 0, d_sent = 0, i_done = 0, d_done = 0;
            bit checked_d_blocked = 0;
            logic [63:0] got_i = 0, got_d = 0;
            arb_i.valid = 1; arb_i.addr = 'h20; arb_i.wen = 0;
            for (int cyc = 0; cyc < 50 && !(i_done && d_done); cyc++) begin
                // 2サイクル遅れて D を発行
                if (cyc == 2 && !d_sent) begin
                    arb_d.valid = 1; arb_d.addr = 'h10; arb_d.wen = 0;
                end
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                if (arb_i.valid && arb_i.ready) i_sent = 1;
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_i.rvalid) begin
                    if (d_sent && !d_done) begin
                        assert (arb_i.ready) else $fatal(1, "FAIL arbiter S4: I ready should be 1 on I rvalid");
                        assert (!arb_d.ready) else $fatal(1, "FAIL arbiter S4: D ready must stay 0 on I rvalid while D pending");
                        checked_d_blocked = 1;
                    end
                    i_done = 1; got_i = arb_i.rdata;
                end
                if (arb_d.rvalid) begin d_done = 1; got_d = arb_d.rdata; end
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    resp_data = mem[idx];
                    out_busy = 1; resp_cnt = 3; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (i_sent) arb_i.valid = 0;
                if (d_sent) arb_d.valid = 0;
            end
            assert (i_done && d_done && checked_d_blocked && got_i == 64'hcafe_babe_dead_beef && got_d == 64'h1122_3344_5566_aabb)
                else $fatal(1, "FAIL arbiter S4: i_done=%0d d_done=%0d checked=%0d got_i=%h got_d=%h",
                            i_done, d_done, checked_d_blocked, got_i, got_d);
        end

        // Scenario 5: I 応答と同一サイクルに次の I 要求を受け付ける（0x10 -> 0x20）
        begin
            bit i1_sent = 0, i2_sent = 0, i1_done = 0, i2_done = 0;
            bit same_cyc_accept = 0;
            logic [63:0] got_i1 = 0, got_i2 = 0;
            arb_i.valid = 1; arb_i.addr = 'h10; arb_i.wen = 0;
            for (int cyc = 0; cyc < 50 && !(i1_done && i2_done); cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!arb_d.rvalid) else $fatal(1, "FAIL arbiter S5: unexpected D rvalid");
                if (i1_sent && !i1_done && !arb_i.rvalid) begin
                    assert (!arb_i.ready) else $fatal(1, "FAIL arbiter S5: I ready rose before rvalid");
                end
                if (!i1_sent && arb_i.valid && arb_i.ready) begin
                    i1_sent = 1;
                end else if (i1_sent && !i2_sent && arb_i.valid && arb_i.ready) begin
                    assert (arb_i.rvalid) else $fatal(1, "FAIL arbiter S5: I2 accepted without rvalid");
                    i2_sent = 1;
                    same_cyc_accept = 1;
                end
                if (arb_i.rvalid) begin
                    if (!i1_done) begin
                        assert (arb_i.ready) else $fatal(1, "FAIL arbiter S5: I ready should be 1 on I rvalid");
                        i1_done = 1; got_i1 = arb_i.rdata;
                    end else begin
                        i2_done = 1; got_i2 = arb_i.rdata;
                    end
                end
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    resp_data = mem[idx];
                    out_busy = 1; resp_cnt = 2; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (i1_sent && !i2_sent) begin
                    // 1つ目の受理直後から2つ目の要求を出し続け、rvalid のサイクルでの同時受理を検証
                    arb_i.valid = 1; arb_i.addr = 'h20; arb_i.wen = 0;
                end else if (i2_sent) begin
                    arb_i.valid = 0;
                end
            end
            assert (i1_done && i2_done && same_cyc_accept &&
                    got_i1 == 64'h1122_3344_5566_aabb && got_i2 == 64'hcafe_babe_dead_beef)
                else $fatal(1, "FAIL arbiter S5: i1_done=%0d i2_done=%0d same=%0d got_i1=%h got_i2=%h",
                            i1_done, i2_done, same_cyc_accept, got_i1, got_i2);
        end

        // Scenario 6: I/D 同時要求時、D 応答のサイクルに I ready は 0 のまま維持しつつ、D の次要求を同時受理する
        begin
            bit i_sent = 0, d1_sent = 0, d2_sent = 0;
            bit i_done = 0, d1_done = 0, d2_done = 0;
            bit checked_i_blocked = 0, d_same_cyc_accept = 0;
            logic [63:0] got_i = 0, got_d1 = 0;
            arb_i.valid = 1; arb_i.addr = 'h10; arb_i.wen = 0;
            arb_d.valid = 1; arb_d.addr = 'h20; arb_d.wen = 0;
            for (int cyc = 0; cyc < 60 && !(i_done && d1_done && d2_done); cyc++) begin
                arb_out.rvalid = out_busy && (resp_cnt == 0);
                arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
                arb_out.ready  = !out_busy && (ready_wait == 0);
                #1;
                assert (!(arb_i.rvalid && arb_d.rvalid))
                    else $fatal(1, "FAIL arbiter S6: both I and D rvalid at same cycle");
                if (d1_sent && !d1_done && !arb_d.rvalid) begin
                    assert (!arb_d.ready && !arb_i.ready)
                        else $fatal(1, "FAIL arbiter S6: ready rose prematurely");
                end
                if (!i_sent && arb_i.valid && arb_i.ready) i_sent = 1;
                if (!d1_sent && arb_d.valid && arb_d.ready) begin
                    d1_sent = 1;
                end else if (d1_sent && !d2_sent && arb_d.valid && arb_d.ready) begin
                    assert (arb_d.rvalid) else $fatal(1, "FAIL arbiter S6: D2 accepted without D rvalid");
                    d2_sent = 1;
                    d_same_cyc_accept = 1;
                end
                if (arb_d.rvalid) begin
                    if (!d1_done) begin
                        assert (arb_d.ready) else $fatal(1, "FAIL arbiter S6: D ready should be 1 on D rvalid");
                        assert (!arb_i.ready) else $fatal(1, "FAIL arbiter S6: I ready must stay 0 on D rvalid while I pending");
                        checked_i_blocked = 1;
                        d1_done = 1; got_d1 = arb_d.rdata;
                    end else begin
                        d2_done = 1;
                    end
                end
                if (arb_i.rvalid) begin
                    assert (d1_done && d2_done) else $fatal(1, "FAIL arbiter S6: I served before pending D");
                    i_done = 1; got_i = arb_i.rdata;
                end
                if (arb_out.valid && arb_out.ready) begin
                    logic [3:0] idx = arb_out.addr[6:3];
                    if (arb_out.wen) begin
                        for (int b = 0; b < 8; b++)
                            if (arb_out.wmask[b]) mem[idx][b*8 +: 8] = arb_out.wdata[b*8 +: 8];
                        resp_data = 64'd0;
                    end else begin
                        resp_data = mem[idx];
                    end
                    out_busy = 1; resp_cnt = 2; ready_wait = 1;
                end else if (out_busy) begin
                    if (resp_cnt == 0) out_busy = 0; else resp_cnt--;
                end else if (arb_out.valid && ready_wait > 0) ready_wait--;
                tick();
                if (i_sent) arb_i.valid = 0;
                if (d1_sent && !d2_sent) begin
                    arb_d.valid = 1; arb_d.addr = 'h30; arb_d.wen = 1;
                    arb_d.wdata = 64'h0123_4567_89ab_cdef; arb_d.wmask = 8'hff;
                end else if (d2_sent) begin
                    arb_d.valid = 0;
                end
            end
            assert (i_done && d1_done && d2_done && checked_i_blocked && d_same_cyc_accept &&
                    got_d1 == 64'hcafe_babe_dead_beef &&
                    got_i == 64'h1122_3344_5566_aabb &&
                    mem[6] == 64'h0123_4567_89ab_cdef)
                else $fatal(1, "FAIL arbiter S6: i_done=%0d d1=%0d d2=%0d blk=%0d same=%0d got_i=%h mem[6]=%h",
                            i_done, d1_done, d2_done, checked_i_blocked, d_same_cyc_accept, got_i, mem[6]);
        end
    endtask

    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN del_s();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN del_m();
    logic [7:0]  del_min, del_max;
    logic        del_stall_en;
    logic [15:0] del_seed;
    core_membus_delay delay_dut(clk, rst, del_min, del_max, del_stall_en, del_seed, del_s, del_m);

    task automatic delay_req(
        input  Addr         addr,
        input  bit          wen,
        input  logic [63:0] wdata,
        input  logic [7:0]  wmask,
        inout  logic [63:0] mem [0:15],
        output logic [63:0] rdata,
        output int          wait_cycles,
        output int          ready_stalls
    );
        bit sent = 0, done = 0, m_busy = 0;
        logic [63:0] m_rdata = 0;
        wait_cycles = 0;
        ready_stalls = 0;
        rdata = 0;

        del_s.valid = 1; del_s.addr = addr; del_s.wen = wen;
        del_s.wdata = wdata; del_s.wmask = wmask;
        del_m.ready = 1; del_m.rvalid = 0; del_m.rdata = 0;

        for (int cyc = 0; cyc < 100 && !done; cyc++) begin
            del_m.rvalid = m_busy;
            del_m.rdata  = m_busy ? m_rdata : 64'd0;
            del_m.ready  = !m_busy;
            #1;
            if (!sent) begin
                if (del_s.valid && del_s.ready) sent = 1;
                else ready_stalls++;
            end else begin
                wait_cycles++;
            end
            if (del_s.rvalid) begin
                done = 1;
                rdata = del_s.rdata;
            end
            if (del_m.valid && del_m.ready) begin
                logic [3:0] idx = del_m.addr[6:3];
                if (del_m.wen) begin
                    for (int b = 0; b < 8; b++)
                        if (del_m.wmask[b]) mem[idx][b*8 +: 8] = del_m.wdata[b*8 +: 8];
                    m_rdata = 64'd0;
                end else begin
                    m_rdata = mem[idx];
                end
                m_busy = 1;
            end else if (m_busy) begin
                m_busy = 0;
            end
            tick();
            if (sent) del_s.valid = 0;
        end
        assert (done) else $fatal(1, "FAIL delay_test: request timed out (addr=%h wen=%0d)", addr, wen);
    endtask

    task automatic delay_test;
        logic [63:0] mem [0:15];
        logic [63:0] got;
        int wcyc, stalls, min_seen, max_seen, total_stalls;

        for (int i = 0; i < 16; i++) mem[i] = 64'd0;
        del_s.valid = 0; del_s.addr = 0; del_s.wen = 0; del_s.wdata = 0; del_s.wmask = 0;
        del_m.ready = 1; del_m.rvalid = 0; del_m.rdata = 0;

        // S1: 固定 5 サイクル遅延 (stall なし)
        del_min = 8'd5; del_max = 8'd5; del_stall_en = 0; del_seed = 16'h1234;
        reset();
        delay_req('h10, 1, 64'hdead_beef_1234_5678, 8'hff, mem, got, wcyc, stalls);
        assert (wcyc >= 5 && stalls == 0)
            else $fatal(1, "FAIL delay S1 write: wcyc=%0d stalls=%0d", wcyc, stalls);
        delay_req('h10, 0, 64'd0, 8'h00, mem, got, wcyc, stalls);
        assert (got == 64'hdead_beef_1234_5678 && wcyc >= 5 && stalls == 0)
            else $fatal(1, "FAIL delay S1 read: got=%h wcyc=%0d stalls=%0d", got, wcyc, stalls);

        // S2: 固定 0 サイクル遅延 (最小境界)
        del_min = 8'd0; del_max = 8'd0; del_stall_en = 0;
        reset();
        delay_req('h10, 1, 64'h0000_0000_0000_cafe, 8'h03, mem, got, wcyc, stalls);
        delay_req('h10, 0, 64'd0, 8'h00, mem, got, wcyc, stalls);
        assert (got == 64'hdead_beef_1234_cafe)
            else $fatal(1, "FAIL delay S2: got=%h", got);

        // S3: 疑似乱数遅延 (2..10 サイクル) + ready 揺らし
        del_min = 8'd2; del_max = 8'd10; del_stall_en = 1; del_seed = 16'hace1;
        reset();
        min_seen = 999; max_seen = 0; total_stalls = 0;
        for (int k = 0; k < 12; k++) begin
            Addr a = {57'd0, 4'(k), 3'd0};
            logic [63:0] val = 64'h0101_0101_0000_0000 | 64'(k * 17 + 3);
            delay_req(a, 1, val, 8'hff, mem, got, wcyc, stalls);
            if (wcyc < min_seen) min_seen = wcyc;
            if (wcyc > max_seen) max_seen = wcyc;
            total_stalls += stalls;
            delay_req(a, 0, 64'd0, 8'h00, mem, got, wcyc, stalls);
            assert (got == val) else $fatal(1, "FAIL delay S3[%0d]: got=%h expected=%h", k, got, val);
            if (wcyc < min_seen) min_seen = wcyc;
            if (wcyc > max_seen) max_seen = wcyc;
            total_stalls += stalls;
        end
        assert (min_seen >= 2 && max_seen > min_seen && total_stalls > 0)
            else $fatal(1, "FAIL delay S3 variance: min=%0d max=%0d stalls=%0d", min_seen, max_seen, total_stalls);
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
        arbiter_test();
        $display("PASS membus_arbiter");
        delay_test();
        $display("PASS membus_delay");
        bimodal(); $display("PASS 36 bimodal");
        multiply(0, 2); multiply(1, 3); multiply('hffff, 3);
        multiply('h10000, 4); multiply(64'h8000000000000000, 6); multiply('1, 6);
        $display("PASS 38 MULHU latency");
        interrupts(0); interrupts(1);
        $display("PASS 41 42 43 ACLINT and interrupt vectors");
        $finish;
    end
endmodule
