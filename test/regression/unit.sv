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
        bimodal(); $display("PASS 36 bimodal");
        multiply(0, 2); multiply(1, 3); multiply('hffff, 3);
        multiply('h10000, 4); multiply(64'h8000000000000000, 6); multiply('1, 6);
        $display("PASS 38 MULHU latency");
        interrupts(0); interrupts(1);
        $display("PASS 41 42 43 ACLINT and interrupt vectors");
        $finish;
    end
endmodule
