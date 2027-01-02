module unit_amo;
    import core_eei::*;

`include "common.svh"

    core_core_data_if req();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN bus();
    core_amounit amo(clk, rst, req, bus);

    task automatic clear_if;
        req.valid = 0;
        req.wen = 0;
        req.is_amo = 0;
        req.aq = 0;
        req.rl = 0;
        req.amoop = AMOOp_ADD;
        req.funct3 = 0;
        req.addr = 0;
        req.wdata = 0;
        req.wmask = 0;
        bus.ready = 0;
        bus.rvalid = 0;
        bus.rdata = 0;
    endtask

    // 既存: AMOADD.D の読み出し応答待ち・書き込み受理待ち 3x3 通り
    task automatic amoadd(input int read_wait, write_wait);
        clear_if();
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

    // 初回 bus.ready=0 ストール (AMOLoadReady) + 上流入力変化 + 遅延 write 応答 (AMOStoreValid)
    task automatic amo_initial_stall(input int load_ready_wait, input int store_ready_wait, input int store_resp_wait);
        clear_if();
        reset();
        req.valid = 1;
        req.is_amo = 1;
        req.amoop = AMOOp_ADD;
        req.funct3 = 3;
        req.addr = 'h8100;
        req.wdata = 64'd5;
        req.wmask = 8'hff;
        bus.ready = 0;
        #1;
        assert (req.ready && bus.valid && !bus.wen && bus.addr == 'h8100)
            else $fatal(1, "FAIL amo_initial_stall: initial accept mismatch");
        tick();

        // 受理直後に上流入力を別値へ書き換え、slave_saved が壊れないことを検証
        req.valid = 0;
        req.addr = 'h9998;
        req.wdata = 64'hdead_beef;
        req.amoop = AMOOp_XOR;

        // AMOLoadReady で load_ready_wait サイクル待機
        for (int i = 0; i < load_ready_wait; i++) begin
            bus.ready = (i == load_ready_wait - 1);
            #1;
            assert (!req.ready && !req.rvalid && bus.valid && !bus.wen && bus.addr == 'h8100)
                else $fatal(1, "FAIL amo_initial_stall: AMOLoadReady mismatch at i=%0d", i);
            tick();
        end
        bus.ready = 0;

        // AMOLoadValid: 2サイクル待ってから rdata=40 を返却
        repeat (2) begin
            #1; assert (!bus.valid && !req.rvalid);
            tick();
        end
        bus.rvalid = 1;
        bus.rdata = 64'd40;
        #1; assert (!bus.valid && !req.rvalid);
        tick();
        bus.rvalid = 0;
        bus.rdata = 0;

        // AMOStoreReady
        for (int i = 0; i <= store_ready_wait; i++) begin
            bus.ready = (i == store_ready_wait);
            #1;
            assert (!req.ready && !req.rvalid && bus.valid && bus.wen &&
                    bus.addr == 'h8100 && bus.wdata == 64'd45 && bus.wmask == 8'hff)
                else $fatal(1, "FAIL amo_initial_stall: AMOStoreReady mismatch at i=%0d wdata=%h", i, bus.wdata);
            tick();
        end
        bus.ready = 0;

        // AMOStoreValid: 長時間応答待ちでも再発行せず、応答時に旧値40を一度だけ返す
        repeat (store_resp_wait) begin
            #1; assert (!bus.valid && !req.rvalid && !req.ready);
            tick();
        end
        bus.rvalid = 1;
        #1;
        assert (!bus.valid && req.rvalid && req.ready && req.rdata == 64'd40)
            else $fatal(1, "FAIL amo_initial_stall: final response rdata=%0d", req.rdata);
        tick();
        bus.rvalid = 0;
        #1; assert (!bus.valid && !req.rvalid && req.ready);
    endtask

    // AMOStoreValid && master.rvalid の同一サイクルで次の AMO を連続受理する
    task automatic amo_back_to_back;
        clear_if();
        reset();
        // 1つ目: AMOADD.D 0x8200 (+10), 旧値 100 -> 書込 110
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_ADD; req.funct3 = 3;
        req.addr = 'h8200; req.wdata = 10; req.wmask = 8'hff;
        bus.ready = 1;
        #1; assert (req.ready && bus.valid && !bus.wen && bus.addr == 'h8200);
        tick();
        req.valid = 0;
        bus.rvalid = 1; bus.rdata = 100;
        #1; tick();
        bus.rvalid = 0;
        #1; assert (bus.valid && bus.wen && bus.addr == 'h8200 && bus.wdata == 110);
        tick();

        // 1つ目の書き込み応答と同サイクルに 2つ目 (AMOSWAP.D 0x8208 = 0x5555) を発行
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SWAP; req.funct3 = 3;
        req.addr = 'h8208; req.wdata = 64'h5555; req.wmask = 8'hff;
        bus.rvalid = 1; bus.ready = 1;
        #1;
        assert (req.rvalid && req.rdata == 100 && req.ready && bus.valid && !bus.wen && bus.addr == 'h8208)
            else $fatal(1, "FAIL amo_back_to_back: handoff mismatch");
        tick();
        req.valid = 0;
        bus.rvalid = 1; bus.rdata = 64'h1234;
        #1; tick();
        bus.rvalid = 0;
        #1; assert (bus.valid && bus.wen && bus.addr == 'h8208 && bus.wdata == 64'h5555);
        tick();
        bus.rvalid = 1;
        #1; assert (req.rvalid && req.rdata == 64'h1234);
        tick();
        bus.rvalid = 0;
    endtask

    // LR/SC のストール (WaitReady / WaitValid) と SC 失敗時のバス副作用ゼロ
    task automatic lr_sc_stalled;
        clear_if();
        reset();

        // 1) 予約なし SC -> SCFail (下流バス要求なし, rdata=1)
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SC; req.funct3 = 3;
        req.addr = 'h8300; req.wdata = 64'h1111; req.wmask = 8'hff;
        bus.ready = 1;
        #1; assert (req.ready && !bus.valid) else $fatal(1, "FAIL lr_sc: unreserved SC emitted bus.valid");
        tick();
        req.valid = 0;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'd1)
            else $fatal(1, "FAIL lr_sc: unreserved SC expected rdata=1 got=%h", req.rdata);
        tick();

        // 2) LR を bus.ready=0 で2サイクルストール (WaitReady -> WaitValid)
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_LR; req.funct3 = 3;
        req.addr = 'h8300; req.wdata = 0; req.wmask = 0;
        bus.ready = 0;
        #1; assert (req.ready && bus.valid && !bus.wen && bus.addr == 'h8300);
        tick();
        req.valid = 0; req.addr = 'h9000;
        // WaitReady 2サイクル
        #1; assert (!req.ready && bus.valid && !bus.wen && bus.addr == 'h8300);
        tick();
        bus.ready = 1;
        #1; assert (!req.ready && bus.valid && !bus.wen && bus.addr == 'h8300);
        tick();
        bus.ready = 0;
        // WaitValid 応答待ち
        #1; assert (!bus.valid && !req.rvalid);
        tick();
        bus.rvalid = 1; bus.rdata = 64'hcafe_1234;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'hcafe_1234);
        tick();
        bus.rvalid = 0; bus.rdata = 0;

        // 3) 予約済みアドレスへの SC を bus.ready=0 で2サイクルストール -> 成功 (rdata=0)
        //    予約は受理時点で消費されるが WaitReady 中も成功扱いであること
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SC; req.funct3 = 3;
        req.addr = 'h8300; req.wdata = 64'h2222; req.wmask = 8'hff;
        bus.ready = 0;
        #1; assert (req.ready && bus.valid && bus.wen && bus.addr == 'h8300 && bus.wdata == 64'h2222);
        tick();
        req.valid = 0; req.addr = 'h9008;
        // WaitReady 2サイクル
        #1; assert (!req.ready && bus.valid && bus.wen && bus.addr == 'h8300 && bus.wdata == 64'h2222);
        tick();
        bus.ready = 1;
        #1; assert (!req.ready && bus.valid && bus.wen && bus.addr == 'h8300 && bus.wdata == 64'h2222);
        tick();
        bus.ready = 0;
        // SCSuccess 応答待ち
        #1; assert (!bus.valid && !req.rvalid);
        tick();
        bus.rvalid = 1; bus.rdata = 64'hffff;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'd0)
            else $fatal(1, "FAIL lr_sc: stalled SC expected 0 got=%h", req.rdata);
        tick();
        bus.rvalid = 0;

        // 4) 成功直後の再 SC は予約消費済みのため失敗 (バス要求なし, rdata=1)
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SC; req.funct3 = 3;
        req.addr = 'h8300; req.wdata = 64'h3333; req.wmask = 8'hff;
        bus.ready = 1;
        #1; assert (req.ready && !bus.valid);
        tick();
        req.valid = 0;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'd1);
        tick();

        // 5) LR(0x8308) -> 別アドレス SC(0x8310) 失敗 (バス要求なし) -> 元アドレス SC(0x8308) も失敗
        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_LR; req.funct3 = 3;
        req.addr = 'h8308; bus.ready = 1;
        #1; assert (req.ready && bus.valid && !bus.wen);
        tick();
        req.valid = 0; bus.rvalid = 1; bus.rdata = 64'd99;
        #1; assert (req.rvalid && req.rdata == 64'd99);
        tick();
        bus.rvalid = 0;

        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SC; req.funct3 = 3;
        req.addr = 'h8310; req.wdata = 64'h4444; req.wmask = 8'hff;
        #1; assert (req.ready && !bus.valid);
        tick();
        req.valid = 0;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'd1);
        tick();

        req.valid = 1; req.is_amo = 1; req.amoop = AMOOp_SC; req.funct3 = 3;
        req.addr = 'h8308; req.wdata = 64'h5555; req.wmask = 8'hff;
        #1; assert (req.ready && !bus.valid);
        tick();
        req.valid = 0;
        #1; assert (!bus.valid && req.rvalid && req.rdata == 64'd1);
        tick();
    endtask

    // 32bit AMO.W (下位ワード addr[2]=0 / 上位ワード addr[2]=1) の全9演算と符号境界
    task automatic check_amo_word(
        input AMOOp        op,
        input bit          upper,
        input logic [31:0] init_lo,
        input logic [31:0] init_hi,
        input logic [31:0] operand,
        input logic [31:0] expected_res
    );
        logic [63:0] mem_val = {init_hi, init_lo};
        logic [63:0] exp_wdata = upper ? {expected_res, init_lo} : {init_hi, expected_res};
        logic [7:0]  exp_wmask = upper ? 8'hf0 : 8'h0f;
        Addr         addr = upper ? 64'h8404 : 64'h8400;

        clear_if();
        reset();
        req.valid = 1;
        req.is_amo = 1;
        req.amoop = op;
        req.funct3 = 3'b010;
        req.addr = addr;
        req.wdata = upper ? {operand, 32'h0} : {32'h0, operand};
        req.wmask = exp_wmask;
        bus.ready = 1;
        #1; assert (req.ready && bus.valid && !bus.wen && bus.addr == addr);
        tick();
        req.valid = 0;
        bus.rvalid = 1;
        bus.rdata = mem_val;
        #1; tick();
        bus.rvalid = 0;
        #1;
        assert (bus.valid && bus.wen && bus.addr == addr &&
                bus.wdata == exp_wdata && bus.wmask == exp_wmask)
            else $fatal(1, "FAIL amo_word op=%0d upper=%0d: got wdata=%h wmask=%h (expected %h %h)",
                        op, upper, bus.wdata, bus.wmask, exp_wdata, exp_wmask);
        tick();
        bus.rvalid = 1;
        #1;
        assert (req.rvalid && req.rdata == mem_val)
            else $fatal(1, "FAIL amo_word op=%0d upper=%0d: rdata=%h expected=%h", op, upper, req.rdata, mem_val);
        tick();
        bus.rvalid = 0;
    endtask

    task automatic amo_word_lanes;
        // 符号境界: init = 0x8000_0000 (-2^31), operand = 0x7fff_ffff (+2^31-1)
        // 反対側レーン = 0x1234_5678 が壊れないことも同時に検証
        for (int u = 0; u < 2; u++) begin
            bit upper = u[0];
            logic [31:0] lo = upper ? 32'h1234_5678 : 32'h8000_0000;
            logic [31:0] hi = upper ? 32'h8000_0000 : 32'h1234_5678;
            logic [31:0] opnd = 32'h7fff_ffff;
            check_amo_word(AMOOp_ADD,  upper, lo, hi, opnd, 32'hffff_ffff);
            check_amo_word(AMOOp_SWAP, upper, lo, hi, opnd, 32'h7fff_ffff);
            check_amo_word(AMOOp_XOR,  upper, lo, hi, opnd, 32'hffff_ffff);
            check_amo_word(AMOOp_OR,   upper, lo, hi, opnd, 32'hffff_ffff);
            check_amo_word(AMOOp_AND,  upper, lo, hi, opnd, 32'h0000_0000);
            check_amo_word(AMOOp_MIN,  upper, lo, hi, opnd, 32'h8000_0000);
            check_amo_word(AMOOp_MAX,  upper, lo, hi, opnd, 32'h7fff_ffff);
            check_amo_word(AMOOp_MINU, upper, lo, hi, opnd, 32'h7fff_ffff);
            check_amo_word(AMOOp_MAXU, upper, lo, hi, opnd, 32'h8000_0000);
        end
    endtask

    // 通常アクセス (is_amo=0) の WaitReady -> WaitValid
    task automatic normal_stalled;
        clear_if();
        reset();
        req.valid = 1; req.is_amo = 0; req.wen = 1;
        req.addr = 'h8500; req.wdata = 64'hdead_beef_cafe_babe; req.wmask = 8'hff;
        bus.ready = 0;
        #1; assert (req.ready && bus.valid && bus.wen && bus.addr == 'h8500);
        tick();
        req.valid = 0; req.addr = 'h0; req.wdata = 0;
        #1; assert (!req.ready && bus.valid && bus.wen && bus.addr == 'h8500 && bus.wdata == 64'hdead_beef_cafe_babe);
        tick();
        bus.ready = 1;
        #1; assert (!req.ready && bus.valid && bus.wen && bus.addr == 'h8500);
        tick();
        bus.ready = 0;
        bus.rvalid = 1;
        #1; assert (!bus.valid && req.rvalid);
        tick();
        bus.rvalid = 0;
    endtask

    initial begin
        int delays[3] = '{0, 1, 5};
        foreach (delays[i]) foreach (delays[j]) amoadd(delays[i], delays[j]);
        $display("PASS 04 AMO handshakes");
        amo_initial_stall(3, 2, 4);
        amo_back_to_back();
        lr_sc_stalled();
        amo_word_lanes();
        normal_stalled();
        $display("PASS amounit stalls, LR/SC and AMO.W lanes");
        $display("UNIT DONE");
        $finish;
    end
endmodule
