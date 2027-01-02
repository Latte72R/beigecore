module unit_arbiter;
    import core_eei::*;

`include "common.svh"

    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_i();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_d();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN arb_out();
    core_membus_arbiter arbiter(clk, rst, arb_i, arb_d, arb_out);

    logic [63:0] arb_mem [0:15];
    bit          out_busy;
    int          ready_wait;
    int          resp_cnt;
    logic [63:0] resp_data;

    task automatic drive_slave;
        arb_out.rvalid = out_busy && (resp_cnt == 0);
        arb_out.rdata  = arb_out.rvalid ? resp_data : 64'd0;
        arb_out.ready  = !out_busy && (ready_wait == 0);
    endtask

    task automatic update_slave(input int next_resp_cnt, input int next_ready_wait);
        if (arb_out.valid && arb_out.ready) begin
            logic [3:0] idx = arb_out.addr[6:3];
            if (arb_out.wen) begin
                for (int b = 0; b < 8; b++)
                    if (arb_out.wmask[b]) arb_mem[idx][b*8 +: 8] = arb_out.wdata[b*8 +: 8];
                resp_data = 64'd0;
            end else begin
                resp_data = arb_mem[idx];
            end
            out_busy = 1;
            resp_cnt = next_resp_cnt;
            ready_wait = next_ready_wait;
        end else if (out_busy) begin
            if (resp_cnt == 0) out_busy = 0;
            else resp_cnt--;
        end else if (arb_out.valid && ready_wait > 0) begin
            ready_wait--;
        end
    endtask

    task automatic arbiter_test;
        for (int i = 0; i < 16; i++) arb_mem[i] = 64'd0;
        arb_i.valid = 0; arb_i.addr = 0; arb_i.wen = 0; arb_i.wdata = 0; arb_i.wmask = 0;
        arb_d.valid = 0; arb_d.addr = 0; arb_d.wen = 0; arb_d.wdata = 0; arb_d.wmask = 0;
        arb_out.ready = 0; arb_out.rvalid = 0; arb_out.rdata = 0;
        out_busy = 0; ready_wait = 0; resp_cnt = 0; resp_data = 0;
        reset();

        // Scenario 1a: D Write 0x10 = 64'h11223344_55667788 (wmask=ff)
        begin
            bit d_sent = 0, d_done = 0;
            arb_d.valid = 1; arb_d.addr = 'h10; arb_d.wen = 1;
            arb_d.wdata = 64'h1122_3344_5566_7788; arb_d.wmask = 8'hff;
            for (int cyc = 0; cyc < 30 && !d_done; cyc++) begin
                drive_slave();
                #1;
                assert (!arb_i.rvalid) else $fatal(1, "FAIL arbiter S1a: unexpected I rvalid");
                if (out_busy && !arb_out.rvalid)
                    assert (!arb_out.valid) else $fatal(1, "FAIL arbiter S1a: out_membus.valid while busy");
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_d.rvalid) d_done = 1;
                update_slave(3, 2);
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
                drive_slave();
                #1;
                assert (!arb_i.rvalid) else $fatal(1, "FAIL arbiter S1b: unexpected I rvalid");
                if (arb_d.valid && arb_d.ready) d_sent = 1;
                if (arb_d.rvalid) d_done = 1;
                update_slave(2, 1);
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
                drive_slave();
                #1;
                assert (!arb_d.rvalid) else $fatal(1, "FAIL arbiter S2: unexpected D rvalid");
                if (arb_i.valid && arb_i.ready) i_sent = 1;
                if (arb_i.rvalid) begin i_done = 1; got = arb_i.rdata; end
                update_slave(2, 1);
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
                drive_slave();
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
                update_slave(2, 1);
                tick();
                if (i_sent) arb_i.valid = 0;
                if (d_sent) arb_d.valid = 0;
            end
            assert (i_done && d_done && got_i == 64'h1122_3344_5566_aabb && arb_mem[4] == 64'hcafe_babe_dead_beef)
                else $fatal(1, "FAIL arbiter S3: i_done=%0d d_done=%0d got_i=%h arb_mem[4]=%h",
                            i_done, d_done, got_i, arb_mem[4]);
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
                drive_slave();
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
                update_slave(3, 1);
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
                drive_slave();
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
                update_slave(2, 1);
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
                drive_slave();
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
                update_slave(2, 1);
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
                    arb_mem[6] == 64'h0123_4567_89ab_cdef)
                else $fatal(1, "FAIL arbiter S6: i_done=%0d d1=%0d d2=%0d blk=%0d same=%0d got_i=%h arb_mem[6]=%h",
                            i_done, d1_done, d2_done, checked_i_blocked, d_same_cyc_accept, got_i, arb_mem[6]);
        end
    endtask

    initial begin
        arbiter_test();
        $display("PASS membus_arbiter");
        $display("UNIT DONE");
        $finish;
    end
endmodule
