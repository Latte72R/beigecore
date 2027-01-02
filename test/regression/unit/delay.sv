module unit_delay;
    import core_eei::*;

`include "common.svh"

    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN del_s();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN del_m();
    logic [7:0]  del_min, del_max;
    logic        del_stall_en;
    logic [15:0] del_seed;
    core_membus_delay delay_dut(clk, rst, del_min, del_max, del_stall_en, del_seed, del_s, del_m);

    logic [63:0] del_mem [0:15];

    task automatic delay_req(
        input  Addr         addr,
        input  bit          wen,
        input  logic [63:0] wdata,
        input  logic [7:0]  wmask,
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
                        if (del_m.wmask[b]) del_mem[idx][b*8 +: 8] = del_m.wdata[b*8 +: 8];
                    m_rdata = 64'd0;
                end else begin
                    m_rdata = del_mem[idx];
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
        logic [63:0] got;
        int wcyc, stalls, min_seen, max_seen, total_stalls;

        for (int i = 0; i < 16; i++) del_mem[i] = 64'd0;
        del_s.valid = 0; del_s.addr = 0; del_s.wen = 0; del_s.wdata = 0; del_s.wmask = 0;
        del_m.ready = 1; del_m.rvalid = 0; del_m.rdata = 0;

        // S1: 固定 5 サイクル遅延 (stall なし)
        del_min = 8'd5; del_max = 8'd5; del_stall_en = 0; del_seed = 16'h1234;
        reset();
        delay_req('h10, 1, 64'hdead_beef_1234_5678, 8'hff, got, wcyc, stalls);
        assert (wcyc >= 5 && stalls == 0)
            else $fatal(1, "FAIL delay S1 write: wcyc=%0d stalls=%0d", wcyc, stalls);
        delay_req('h10, 0, 64'd0, 8'h00, got, wcyc, stalls);
        assert (got == 64'hdead_beef_1234_5678 && wcyc >= 5 && stalls == 0)
            else $fatal(1, "FAIL delay S1 read: got=%h wcyc=%0d stalls=%0d", got, wcyc, stalls);

        // S2: 固定 0 サイクル遅延 (最小境界、S1 の上位6バイト保持も検証)
        del_min = 8'd0; del_max = 8'd0; del_stall_en = 0;
        reset();
        delay_req('h10, 1, 64'h0000_0000_0000_cafe, 8'h03, got, wcyc, stalls);
        delay_req('h10, 0, 64'd0, 8'h00, got, wcyc, stalls);
        assert (got == 64'hdead_beef_1234_cafe)
            else $fatal(1, "FAIL delay S2: got=%h", got);

        // S3: 疑似乱数遅延 (2..10 サイクル) + ready 揺らし
        del_min = 8'd2; del_max = 8'd10; del_stall_en = 1; del_seed = 16'hace1;
        reset();
        min_seen = 999; max_seen = 0; total_stalls = 0;
        for (int k = 0; k < 12; k++) begin
            Addr a = {57'd0, 4'(k), 3'd0};
            logic [63:0] val = 64'h0101_0101_0000_0000 | 64'(k * 17 + 3);
            delay_req(a, 1, val, 8'hff, got, wcyc, stalls);
            if (wcyc < min_seen) min_seen = wcyc;
            if (wcyc > max_seen) max_seen = wcyc;
            total_stalls += stalls;
            delay_req(a, 0, 64'd0, 8'h00, got, wcyc, stalls);
            assert (got == val) else $fatal(1, "FAIL delay S3[%0d]: got=%h expected=%h", k, got, val);
            if (wcyc < min_seen) min_seen = wcyc;
            if (wcyc > max_seen) max_seen = wcyc;
            total_stalls += stalls;
        end
        assert (min_seen >= 2 && max_seen > min_seen && total_stalls > 0)
            else $fatal(1, "FAIL delay S3 variance: min=%0d max=%0d stalls=%0d", min_seen, max_seen, total_stalls);
    endtask

    initial begin
        delay_test();
        $display("PASS membus_delay");
        $display("UNIT DONE");
        $finish;
    end
endmodule
