module unit_csr;
    import core_eei::*;
    import core_corectrl::*;

`include "common.svh"

    core_aclint_if irq();
    core___membus_if__eei_MEMBUS_DATA_WIDTH__eei_XLEN timer();
    core_aclint_memory aclint(clk, rst, timer, irq);

    logic         csr_valid, intr_pending, intr_accept, trap, trap_return;
    Addr          csr_pc, intr_pc, vector;
    Inst          inst_bits;
    InstCtrl      ctrl;
    ExceptionInfo expt_info;
    logic [11:0]  csr;
    ArchReg       rs1_areg;
    UIntX         data, rdata;
    PrivMode      priv_mode;

    core_csrunit csru(
        .clk, .rst,
        .valid(csr_valid), .pc(csr_pc), .inst_bits(inst_bits),
        .ctrl, .expt_info(expt_info), .csr_addr(csr), .rs1_areg(rs1_areg), .rs1_data(data),
        .intr_pending, .intr_accept, .intr_pc(intr_pc),
        .rdata(rdata), .mode(priv_mode), .raise_trap(trap), .trap_vector(vector),
        .trap_return(trap_return), .minstret('0), .led(), .aclint(irq)
    );

    task automatic clear_inputs;
        timer.valid = 0; timer.wen = 0; timer.addr = 0; timer.wdata = 0; timer.wmask = 0;
        csr_valid = 0; csr_pc = 'h8000; intr_pc = 'h8002;
        inst_bits = '0; ctrl = '0; expt_info = '0;
        csr = 0; rs1_areg = 5'd1; data = 0;
        intr_accept = 0;
    endtask

    task automatic csr_op(
        input logic [2:0]  funct3,
        input logic [11:0] addr,
        input ArchReg      rs1,
        input UIntX        val,
        input Inst         raw_inst,
        output UIntX       old_val,
        output bit         raised_trap
    );
        csr_valid = 1;
        ctrl = '0;
        ctrl.is_csr = 1;
        ctrl.funct3 = funct3;
        csr = addr;
        rs1_areg = rs1;
        data = val;
        inst_bits = raw_inst;
        #1;
        old_val = rdata;
        raised_trap = trap;
        tick();
        csr_valid = 0;
        ctrl = '0;
        inst_bits = '0;
    endtask

    task automatic csr_write(input logic [11:0] addr, input UIntX val);
        UIntX unused;
        bit raised;
        csr_op(3'b001, addr, 5'd1, val, 32'h0000_1073, unused, raised);
        assert (!raised) else $fatal(1, "FAIL csr_write: unexpected trap addr=%h val=%h", addr, val);
    endtask

    task automatic csr_read(input logic [11:0] addr, output UIntX val);
        bit raised;
        csr_op(3'b010, addr, 5'd0, 64'd0, 32'h0000_2073, val, raised);
        assert (!raised) else $fatal(1, "FAIL csr_read: unexpected trap addr=%h", addr);
    endtask

    task automatic exec_mret(output bit raised_trap, output bit did_return, output Addr next_pc);
        csr_valid = 1;
        ctrl = '0;
        inst_bits = 32'h3020_0073;
        #1;
        raised_trap = trap;
        did_return = trap_return;
        next_pc = vector;
        tick();
        csr_valid = 0;
        inst_bits = '0;
    endtask

    task automatic exec_sret(output bit raised_trap, output bit did_return, output Addr next_pc);
        csr_valid = 1;
        ctrl = '0;
        inst_bits = 32'h1020_0073;
        #1;
        raised_trap = trap;
        did_return = trap_return;
        next_pc = vector;
        tick();
        csr_valid = 0;
        inst_bits = '0;
    endtask

    task automatic aclint_write(input Addr addr, input UIntX val, input logic [7:0] mask);
        timer.valid = 1; timer.wen = 1; timer.addr = addr; timer.wdata = val; timer.wmask = mask;
        tick();
        timer.valid = 0; timer.wen = 0;
    endtask

    task automatic aclint_read(input Addr addr, output UIntX val);
        timer.valid = 1; timer.wen = 0; timer.addr = addr; timer.wmask = 0;
        tick();
        assert (timer.rvalid) else $fatal(1, "FAIL aclint_read: missing rvalid addr=%h", addr);
        val = timer.rdata;
        timer.valid = 0;
    endtask

    task automatic check_msip(input bit expected);
        timer.wen = 0;
        tick();
        assert (irq.msip == expected && timer.rvalid && timer.rdata == 64'(expected));
        timer.wen = 1;
    endtask

    // 既存: ACLINT タイマ・MSIP・割り込みベクタ (Direct / Vectored)
    task automatic interrupts(input bit vector_mode);
        clear_inputs();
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

    // 割り込み優先順位・委譲・特権モード条件・stvec Direct/Vectored
    task automatic csr_priority_and_delegation;
        bit raised, did_ret;
        Addr next_pc;
        UIntX val;

        // 1) M-mode で MSIP(3) と MTIP(7) が同時 pending -> MSIP(3) が優先
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'd1, 8'hff);
        aclint_write(MMAP_ACLINT_MSIP, 64'd1, 8'hff);
        csr_write(CsrAddr_MTVEC, 64'h4001); // Vectored
        csr_write(CsrAddr_MIE, 64'h88);     // MSIE | MTIE
        csr_write(CsrAddr_MSTATUS, 64'h8);  // MIE = 1
        #1;
        assert (irq.msip && irq.mtip && intr_pending)
            else $fatal(1, "FAIL csr_prio: expected both msip and mtip pending");
        intr_accept = 1; intr_pc = 64'h8100;
        #1;
        assert (trap && vector == 64'h400c)
            else $fatal(1, "FAIL csr_prio: MSIP should win, vector=%h", vector);
        tick();
        intr_accept = 0;
        csr_read(CsrAddr_MCAUSE, val);
        assert (val == CsrCause_MACHINE_SOFTWARE_INTERRUPT)
            else $fatal(1, "FAIL csr_prio: mcause=%h", val);

        // 2) S-mode に委譲した SSIP は M-mode では受理されず、S-mode で受理される
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hffff_ffff, 8'hff);
        csr_write(CsrAddr_MTVEC, 64'h5000);
        csr_write(CsrAddr_STVEC, 64'h6001); // Vectored
        csr_write(CsrAddr_MIDELEG, 64'h2);  // delegate SSIP
        csr_write(CsrAddr_SIE, 64'h2);      // SSIE = 1
        csr_write(CsrAddr_MIP, 64'h2);      // SSIP = 1
        csr_write(CsrAddr_MSTATUS, 64'h80a); // MPP=S (01), MIE=1, SIE=1
        #1;
        assert (!intr_pending) else $fatal(1, "FAIL csr_deleg: delegated SSIP must not fire in M-mode");

        // MRET で S-mode へ遷移 (MPIE=0, SIE=1)
        csr_write(CsrAddr_MEPC, 64'h9000);
        exec_mret(raised, did_ret, next_pc);
        assert (raised && did_ret && next_pc == 64'h9000 && priv_mode == PrivMode_S)
            else $fatal(1, "FAIL csr_deleg: mret to S failed mode=%0d pc=%h", priv_mode, next_pc);
        #1;
        assert (intr_pending) else $fatal(1, "FAIL csr_deleg: delegated SSIP should fire in S-mode");
        intr_accept = 1; intr_pc = 64'h9010;
        #1;
        // Vectored stvec (0x6001) + cause 1 * 4 = 0x6004
        assert (trap && vector == 64'h6004)
            else $fatal(1, "FAIL csr_deleg: stvec vectored got=%h", vector);
        tick();
        intr_accept = 0;
        csr_read(CsrAddr_SCAUSE, val);
        assert (val == CsrCause_SUPERVISOR_SOFTWARE_INTERRUPT && priv_mode == PrivMode_S)
            else $fatal(1, "FAIL csr_deleg: scause=%h mode=%0d", val, priv_mode);
        csr_read(CsrAddr_SEPC, val);
        assert (val == 64'h9010) else $fatal(1, "FAIL csr_deleg: sepc=%h", val);

        // 3) Vectored stvec でも同期例外は BASE (0x6000) へ飛ぶ
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hffff_ffff, 8'hff);
        csr_write(CsrAddr_STVEC, 64'h6001);
        csr_write(CsrAddr_MEDELEG, 64'h1 << 9); // delegate S-mode ECALL
        csr_write(CsrAddr_MSTATUS, 64'h800);    // MPP=S
        csr_write(CsrAddr_MEPC, 64'h9100);
        exec_mret(raised, did_ret, next_pc);
        assert (priv_mode == PrivMode_S);
        csr_valid = 1; csr_pc = 64'h9104;
        expt_info.valid = 1; expt_info.cause = CsrCause_ENVIRONMENT_CALL_FROM_S_MODE; expt_info.value = 0;
        #1;
        assert (trap && vector == 64'h6000)
            else $fatal(1, "FAIL csr_deleg: sync exception on vectored stvec got=%h", vector);
        tick();
        csr_valid = 0; expt_info = '0;

        // 4) S-mode で mstatus.MIE=0 でも、M-mode 割り込み (MTIP) は S-mode 割り込み (SSIP) より優先して受理される
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'd1, 8'hff);
        csr_write(CsrAddr_MTVEC, 64'h5000);
        csr_write(CsrAddr_STVEC, 64'h6000);
        csr_write(CsrAddr_MIDELEG, 64'h2);
        csr_write(CsrAddr_MIE, 64'h80);   // MTIE = 1
        csr_write(CsrAddr_SIE, 64'h2);    // SSIE = 1
        csr_write(CsrAddr_MIP, 64'h2);    // SSIP = 1
        // MPP=S, MPIE=0 (mret後にMIE=0), SIE=1
        csr_write(CsrAddr_MSTATUS, 64'h802);
        csr_write(CsrAddr_MEPC, 64'h9200);
        exec_mret(raised, did_ret, next_pc);
        assert (priv_mode == PrivMode_S);
        #1;
        assert (intr_pending) else $fatal(1, "FAIL csr_m_over_s: intr_pending=0");
        intr_accept = 1; intr_pc = 64'h9204;
        #1;
        assert (trap && vector == 64'h5000)
            else $fatal(1, "FAIL csr_m_over_s: M-mode MTIP should beat S-mode SSIP, vector=%h", vector);
        tick();
        intr_accept = 0;
        assert (priv_mode == PrivMode_M) else $fatal(1, "FAIL csr_m_over_s: expected M-mode");
        csr_read(CsrAddr_MCAUSE, val);
        assert (val == CsrCause_MACHINE_TIMER_INTERRUPT)
            else $fatal(1, "FAIL csr_m_over_s: mcause=%h", val);
    endtask

    // Trap 突入と MRET / SRET による MIE/MPIE/MPP, SIE/SPIE/SPP の保存・復元
    task automatic csr_trap_return_state;
        bit raised, did_ret;
        Addr next_pc;
        UIntX st;

        // M-mode trap -> MRET
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hffff_ffff, 8'hff);
        csr_write(CsrAddr_MTVEC, 64'h4000);
        csr_write(CsrAddr_MSTATUS, 64'h8); // MIE=1, MPIE=0, MPP=U
        csr_valid = 1; csr_pc = 64'h8010;
        expt_info.valid = 1; expt_info.cause = CsrCause_ILLEGAL_INSTRUCTION; expt_info.value = 64'hdead;
        #1; assert (trap && vector == 64'h4000);
        tick();
        csr_valid = 0; expt_info = '0;
        csr_read(CsrAddr_MSTATUS, st);
        // MIE=0, MPIE=1 (bit7), MPP=M (2'b11 at bits 12:11)
        assert (st[3] == 1'b0 && st[7] == 1'b1 && st[12:11] == 2'b11)
            else $fatal(1, "FAIL trap_return M entry: mstatus=%h", st);
        exec_mret(raised, did_ret, next_pc);
        assert (raised && did_ret && next_pc == 64'h8010 && priv_mode == PrivMode_M)
            else $fatal(1, "FAIL trap_return M mret: pc=%h mode=%0d", next_pc, priv_mode);
        csr_read(CsrAddr_MSTATUS, st);
        // MIE<-MPIE(1), MPIE<-1, MPP<-U(00)
        assert (st[3] == 1'b1 && st[7] == 1'b1 && st[12:11] == 2'b00)
            else $fatal(1, "FAIL trap_return M exit: mstatus=%h", st);

        // S-mode trap -> SRET
        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hffff_ffff, 8'hff);
        csr_write(CsrAddr_STVEC, 64'h6000);
        csr_write(CsrAddr_MEDELEG, 64'h1 << 9);
        // MPP=S, SIE=1, SPIE=0
        csr_write(CsrAddr_MSTATUS, 64'h802);
        csr_write(CsrAddr_MEPC, 64'h9000);
        exec_mret(raised, did_ret, next_pc);
        assert (priv_mode == PrivMode_S);

        csr_valid = 1; csr_pc = 64'h9020;
        expt_info.valid = 1; expt_info.cause = CsrCause_ENVIRONMENT_CALL_FROM_S_MODE; expt_info.value = 0;
        #1; assert (trap && vector == 64'h6000);
        tick();
        csr_valid = 0; expt_info = '0;
        csr_read(CsrAddr_SSTATUS, st);
        // SIE=0 (bit1), SPIE=1 (bit5), SPP=1 (S, bit8)
        assert (st[1] == 1'b0 && st[5] == 1'b1 && st[8] == 1'b1)
            else $fatal(1, "FAIL trap_return S entry: sstatus=%h", st);
        exec_sret(raised, did_ret, next_pc);
        assert (raised && did_ret && next_pc == 64'h9020 && priv_mode == PrivMode_S)
            else $fatal(1, "FAIL trap_return S sret: pc=%h mode=%0d", next_pc, priv_mode);
        csr_read(CsrAddr_SSTATUS, st);
        // SIE<-SPIE(1), SPIE<-1, SPP<-U(0)
        assert (st[1] == 1'b1 && st[5] == 1'b1 && st[8] == 1'b0)
            else $fatal(1, "FAIL trap_return S exit: sstatus=%h", st);
    endtask

    // CSR アクセス権限境界: read-only CSR (mvendorid), S-mode MRET, mstatus.TSR
    task automatic csr_access_rules;
        UIntX val;
        bit raised, did_ret;
        Addr next_pc;

        clear_inputs();
        reset();
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hffff_ffff, 8'hff);
        csr_write(CsrAddr_MTVEC, 64'h4000);

        // mvendorid (read-only): CSRRS rs1=x0 は成功、rs1!=x0 は Illegal Instruction + mtval=inst_bits
        csr_op(3'b010, CsrAddr_MVENDORID, 5'd0, 64'd1, 32'hf110_2573, val, raised);
        assert (!raised && val == 64'd0)
            else $fatal(1, "FAIL csr_ro: CSRRS x0 failed raised=%0d val=%h", raised, val);
        csr_op(3'b011, CsrAddr_MVENDORID, 5'd0, 64'd1, 32'hf110_3573, val, raised);
        assert (!raised && val == 64'd0)
            else $fatal(1, "FAIL csr_ro: CSRRC x0 failed raised=%0d val=%h", raised, val);
        csr_op(3'b010, CsrAddr_MVENDORID, 5'd1, 64'd1, 32'hf110_a573, val, raised);
        assert (raised) else $fatal(1, "FAIL csr_ro: CSRRS x1 should trap");
        csr_read(CsrAddr_MCAUSE, val);
        assert (val == CsrCause_ILLEGAL_INSTRUCTION) else $fatal(1, "FAIL csr_ro: mcause=%h", val);
        csr_read(CsrAddr_MTVAL, val);
        assert (val == 64'hf110_a573) else $fatal(1, "FAIL csr_ro: mtval=%h", val);

        // S-mode での MRET は Illegal Instruction
        csr_write(CsrAddr_MSTATUS, 64'h800); // MPP=S
        csr_write(CsrAddr_MEPC, 64'h9000);
        exec_mret(raised, did_ret, next_pc);
        assert (priv_mode == PrivMode_S);
        exec_mret(raised, did_ret, next_pc);
        assert (raised && !did_ret && priv_mode == PrivMode_M)
            else $fatal(1, "FAIL csr_mret_s: expected trap to M");
        csr_read(CsrAddr_MCAUSE, val);
        assert (val == CsrCause_ILLEGAL_INSTRUCTION);
        csr_read(CsrAddr_MTVAL, val);
        assert (val == 64'h3020_0073) else $fatal(1, "FAIL csr_mret_s: mtval=%h", val);

        // mstatus.TSR=1 のとき S-mode での SRET は Illegal Instruction
        csr_write(CsrAddr_MSTATUS, (64'd1 << 22) | 64'h800); // TSR=1, MPP=S
        csr_write(CsrAddr_MEPC, 64'h9000);
        exec_mret(raised, did_ret, next_pc);
        assert (priv_mode == PrivMode_S);
        exec_sret(raised, did_ret, next_pc);
        assert (raised && !did_ret && priv_mode == PrivMode_M)
            else $fatal(1, "FAIL csr_tsr: SRET with TSR=1 must trap");
        csr_read(CsrAddr_MCAUSE, val);
        assert (val == CsrCause_ILLEGAL_INSTRUCTION);
        csr_read(CsrAddr_MTVAL, val);
        assert (val == 64'h1020_0073) else $fatal(1, "FAIL csr_tsr: mtval=%h", val);
    endtask

    // ACLINT 部分書き込み (mtimecmp 上位/下位32bit) と SETSSIP / SIP クリア同時衝突
    task automatic aclint_partial_and_setssip;
        UIntX val;
        bit raised;

        clear_inputs();
        reset();
        // mtimecmp = 0x0000_0001_0000_0005 を上位・下位32bitに分けて書き込む
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'h0000_0000_0000_0005, 8'h0f);
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'h0000_0001_0000_0000, 8'hf0);
        aclint_read(MMAP_ACLINT_MTIMECMP, val);
        assert (val == 64'h0000_0001_0000_0005 && !irq.mtip)
            else $fatal(1, "FAIL aclint_partial: mtimecmp=%h mtip=%0d", val, irq.mtip);

        // 上位32bitだけ 0 にして mtimecmp = 5 に戻す -> mtime はすでに > 5 なので mtip が発火
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'h0000_0000_dead_beef, 8'hf0);
        aclint_read(MMAP_ACLINT_MTIMECMP, val);
        assert (val == 64'h0000_0000_0000_0005 && irq.mtip)
            else $fatal(1, "FAIL aclint_partial: upper clear mtimecmp=%h mtip=%0d", val, irq.mtip);

        // 下位32bitだけ 100 にして mtip が解除され、再発火しないこと
        aclint_write(MMAP_ACLINT_MTIMECMP, 64'hdead_beef_0000_0064, 8'h0f);
        aclint_read(MMAP_ACLINT_MTIMECMP, val);
        assert (val == 64'h0000_0000_0000_0064 && !irq.mtip)
            else $fatal(1, "FAIL aclint_partial: lower update mtimecmp=%h mtip=%0d", val, irq.mtip);

        // 外部 SETSSIP と CSR 側の SIP クリアが同一サイクルに衝突しても SSIP を失わない
        csr_write(CsrAddr_MIDELEG, 64'h2);
        csr_write(CsrAddr_MIP, 64'h2);
        timer.valid = 1; timer.wen = 1; timer.addr = MMAP_ACLINT_SETSSIP;
        timer.wdata = 64'd1; timer.wmask = 8'h0f;
        csr_op(3'b011, CsrAddr_SIP, 5'd1, 64'h2, 32'h1440_b073, val, raised); // CSRRC sip, 2
        timer.valid = 0; timer.wen = 0;
        assert (!raised) else $fatal(1, "FAIL setssip_collision: unexpected trap");
        csr_read(CsrAddr_MIP, val);
        assert (val[1] == 1'b1)
            else $fatal(1, "FAIL setssip_collision: SSIP lost on simultaneous SETSSIP + SIP clear (mip=%h)", val);
    endtask

    initial begin
        interrupts(0); interrupts(1);
        $display("PASS 41 42 43 ACLINT and interrupt vectors");
        csr_priority_and_delegation();
        csr_trap_return_state();
        csr_access_rules();
        aclint_partial_and_setssip();
        $display("PASS CSR priority, delegation, trap return and ACLINT partial writes");
        $display("UNIT DONE");
        $finish;
    end
endmodule
