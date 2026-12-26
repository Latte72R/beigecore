.option norvc
.option norelax
.text
.global _start
.macro check reg, expected
    li t6, \expected
    bne \reg, t6, fail
.endm

.macro slow
    li t0, 81
    li t1, 9
    div t2, t0, t1
.endm

_start:
    li s0, 0x10000000
    # Keep the ROB wrap points fixed across assembler versions.
    lui s1, 0x20
    addiw s1, s1, 1
    slli s1, s1, 14
    li s2, 0x100000
    li s3, 0x5555
#if CASE == 1
    slow
branch:
    bnez t2, target
    lbu t3, 0(s0)
target:
    lbu a0, 0(s0)
    lbu a1, 0(s0)
    sb a0, 0(s0)
    sb a1, 0(s0)
    check a0, 65
    check a1, 66
#elif CASE == 2 || CASE == 30 || CASE == 53 || CASE == 55
    la t0, handler
    csrw mtvec, t0
#if CASE == 55
    csrr t0, mvendorid
    bnez t0, fail
#endif
    li a0, 65
    li a1, 0
    li a2, 128
loop:
fault:
#if CASE == 2
    csrrw a0, cycle, zero
#elif CASE == 55
    csrw mvendorid, a0
#elif CASE == 53
    # OpenSBI probes stimecmp (Sstc) and mtopi (Smaia) in M-mode.
#if WRITE
    csrw 0x14d, a0
#else
    csrr a0, PROBE
#endif
#else
    csrrw zero, cycle, zero
#endif
    addi a2, a2, -1
    bnez a2, loop
    check a1, 128
    addi a3, a0, 1
    check a3, 66
    j pass
handler:
    check a0, 65
    csrr t0, mcause
    check t0, 2
    csrr t0, mepc
    la t1, fault
    bne t0, t1, fail
    addi t0, t0, 4
    csrw mepc, t0
    addi a1, a1, 1
    mret
#elif CASE == 3
    li t1, 7
    sd t1, 0(s1)
    amoadd.d a0, t1, (s1)
    addi a1, a0, 1
    ld a2, 0(s1)
    check a0, 7
    check a1, 8
    check a2, 14
#elif CASE == 5
    sd zero, 0(s1)
    slow
branch:
    bnez t2, target
    sd t0, 0(s1)
    sw s3, 0(s2)
target:
    ld a0, 0(s1)
    bnez a0, fail
#elif CASE == 6
    li t0, 0x1122334455667788
    sd t0, 0(s1)
    addi t1, s1, 4
    li t2, 9
    lr.w a0, (t1)
    sc.w a1, t2, (t1)
    sc.w a2, zero, (t1)
    ld a3, 0(s1)
    check a0, 0x11223344
    bnez a1, fail
    beqz a2, fail
    check a3, 0x955667788
#elif CASE == 7
    slow
branch:
    bnez t2, target
branch_jal:
    jal zero, next
next:
    beq zero, zero, fail
target:
    check t2, 9
#elif CASE == 8
    li a0, 0
    .balign 8
    .option rvc
    .rept OFFSET / 2
    c.addi a0, 1
    .endr
    .option norvc
wide:
    addi a0, a0, 4
    .option rvc
narrow:
    c.addi a0, 1
    .option norvc
after:
    check a0, (OFFSET / 2 + 5)
#elif CASE == 9
    li a0, 42
    slow
branch:
    bnez t2, target
first:
    li a0, 1
second:
    li a0, 2
third:
    li a0, 3
target:
    check a0, 42
#elif CASE == 11
    li a0, 0x80005000
    slow
branch:
    bnez t2, target
    lbu a1, OFFSET(a0)
target:
    check t2, 9
#elif CASE == 12
    slow
    lbu a0, 0(s0)
    addi a1, a0, 1
    check a1, 66
#elif CASE == 14
    li a0, 0x1000
    slow
    ld a1, 0(s1)
    ld a2, 0(a0)
    bnez a1, fail
    check a2, 0x00409093080000b7
#elif CASE == 15
    .rept 2
    nop
    .endr
    slow
store:
    sd t2, 0(s1)
load:
    ld a0, 0(s1)
    sd t0, 0(s1)
    ld a1, 0(s1)
    check a0, 9
    check a1, 81
#elif CASE == 16
    li t0, 7
store:
    sd t0, 0(s1)
load:
    ld a1, 0(s1)
branch:
    bnez a1, target
wrong:
    ld a0, 0(s1)
target:
    li a0, 11
    addi a2, a0, 1
    check a2, 12
#elif CASE == 17
    sd s3, -8(s1)
    sd s3, 8(s1)
    li t1, 17
    li a7, 29
    sd zero, 0(s1)
    amoadd.d a0, t1, (s1)
    amoswap.d a1, a7, (s1)
    ld a2, 0(s1)
    ld a3, -8(s1)
    ld a4, 8(s1)
    bnez a0, fail
    check a1, 17
    check a2, 29
    bne a3, s3, fail
    bne a4, s3, fail
#elif CASE == 18
    sd zero, 0(s1)
atomic:
    amoadd.d zero, s3, (s1)
    ld a0, 0(s1)
    bne a0, s3, fail
    check zero, 0
#elif CASE == 19
    addi t1, s1, 128
    sd s3, 0(s1)
    sd s3, 0(t1)
    lr.d t2, (s1)
    sc.d a0, zero, (t1)
    sc.d a1, zero, (s1)
    beqz a0, fail
    beqz a1, fail
    ld t2, 0(s1)
    ld t3, 0(t1)
    bne t2, s3, fail
    bne t3, s3, fail
#elif CASE == 20
    li a0, 32
    li a1, 0
loop:
    sd a0, 0(s1)
    ld t0, 0(s1)
    add a1, a1, t0
    addi s1, s1, 8
    addi a0, a0, -1
    bnez a0, loop
    check a1, 528
#elif CASE == 21
    li t0, 81
    li t1, 9
producer:
    div t0, t0, t1
dependent:
    addi t1, t0, 1
independent:
    li t0, 42
    addi t2, t0, 1
    check t1, 10
    check t0, 42
    check t2, 43
#elif CASE == 22
    li a0, 17
    nop # Align dispatch with the second-stage ALU writeback.
consumer:
    add a1, a0, a0
    check a1, 34
#elif CASE == 23
    li a0, 17
product:
    mul t0, a0, a0
    nop
    nop # Align the load with multiply and ALU completion.
load:
    ld t1, 0(s1)
alu:
    addi t2, a0, 1
    add a1, t0, t1
    add a1, a1, t2
    check a1, 307
#elif CASE == 26
    li t0, 81
    li t1, 9
    ld t2, 0(s1)
branch:
    beqz t2, target
wrong:
    div a0, t0, t1
target:
    mul a0, t0, t1
    check a0, 729
older:
    div a1, t0, t1
younger:
    beqz t2, done
    li a1, 0
done:
    check a1, 9
#elif CASE == 27
    la t0, train
jump:
    jalr ra, 0(t0)
link:
    j fail
train:
    li ra, 0
    la t0, target
    sd t0, 0(s1)
    ld t0, 0(s1)
    j jump
target:
    la t1, link
    bne ra, t1, fail
#elif CASE == 29
    la t0, machine
    csrw mtvec, t0
    la t0, supervisor
    csrw stvec, t0
    li t0, DELEGATE
    csrw medeleg, t0
    li t0, ORIGIN << 11
    csrw mstatus, t0
    la t0, caller
    csrw mepc, t0
    li a0, 0
    mret
caller:
    ecall
    check a0, 1
    j pass
machine:
#if DELEGATE
    j fail
supervisor:
    csrr t0, scause
    check t0, 8 + ORIGIN
    csrr t0, sepc
    la t1, caller
    bne t0, t1, fail
    addi t0, t0, 4
    csrw sepc, t0
    li a0, 1
    sret
#else
    csrr t0, mcause
    check t0, 8 + ORIGIN
    csrr t0, mepc
    la t1, caller
    bne t0, t1, fail
    addi t0, t0, 4
    csrw mepc, t0
    li a0, 1
    mret
supervisor:
    j fail
#endif
#elif CASE == 34
    li a1, 1
    li a0, -1
    blt a0, a1, 1f
    j fail
    .rept GAP
    nop
    .endr
1:  bltu a0, a1, fail
    bge a0, a1, fail
    bgeu a0, a1, pass
    j fail
#elif CASE == 35
    li t0, 3
forward:
    beq zero, zero, target
    j fail
target:
    addi t0, t0, -1
backward:
    bnez t0, forward
#elif CASE == 37
    li t0, -1
    li t1, 2
    mulh a0, t0, t1
    mulhsu a1, t0, t1
    mulhu a2, t0, t1
    li t2, 0x40000000
    mulw a3, t2, t1
    check a0, -1
    check a1, -1
    check a2, 1
    check a3, -2147483648
#elif CASE == 39
.macro signed_div op, remop, lhs, rhs, q, r
    li t0, \lhs
    li t1, \rhs
    \op a0, t0, t1
    \remop a1, t0, t1
    check a0, \q
    check a1, \r
.endm
    signed_div div, rem, -17, 5, -3, -2
    signed_div divw, remw, -17, 5, -3, -2
    signed_div div, rem, 1<<63, -1, 1<<63, 0
    signed_div divw, remw, -2147483648, -1, -2147483648, 0
    signed_div div, rem, 17, 0, -1, 17
    signed_div divw, remw, 17, 0, -1, 17
#elif CASE == 40
    li t0, -1
    li t1, DIVISOR
    divu a0, t0, t1
    remu a1, t0, t1
    check a0, QUOTIENT
    check a1, REMAINDER
#elif CASE == 44
    lw a0, 0(s2)
    sw zero, 0(s2)
    sh s3, 0(s2)
    sd s3, 0(s2)
#elif CASE == 45
wait_rx:
    lbu t0, 5(s0)
    andi t0, t0, 1
    beqz t0, wait_rx
    lbu a0, 0(s0)
    li t0, 48
    sb t0, 0(s0)
    add t0, t0, a0
    sb t0, 0(s0)
#elif CASE == 51
    # Issue #32: take an interrupt without issuing another CSR instruction.
    la t0, handler
#if IRQ == 1
    csrw stvec, t0
    li t0, 2
    csrw mideleg, t0
    csrw sie, t0
    la t0, supervisor
    csrw mepc, t0
    li t0, 0x802
    csrw mstatus, t0
    mret
supervisor:
    li t0, 0x02008000
#else
    csrw mtvec, t0
#if IRQ == 7
    li t0, 0x02004000
    sd zero, 0(t0)
#endif
    li t0, 1 << IRQ
    csrw mie, t0
    csrsi mstatus, 8
    li t0, 0x02000000
#endif
#if IRQ != 7
    li t1, 1
    sw t1, 0(t0)
#endif
    .rept 40
    nop
    .endr
    j fail
handler:
#if IRQ == 1
    csrr t0, scause
#else
    csrr t0, mcause
#endif
    check t0, (1 << 63) | IRQ
#elif CASE == 52
    # Distinguish ACLINT time from the cycle counter and check the upper bits.
    li t0, 0x0200bff8
    li t1, 1 << 40
    sd t1, 0(t0)
    ld a0, 0(t0)
    bltu a0, t1, fail
    csrwi mcounteren, 7
    csrr t0, mcounteren
    check t0, 2
    csrwi mcounteren, MTM
    csrwi scounteren, STM
    la t0, handler
    csrw mtvec, t0
    li t0, ORIGIN << 11
    csrw mstatus, t0
    la t0, caller
    csrw mepc, t0
    mret
caller:
    rdtime a1
#if ORIGIN == 3 || (MTM && (ORIGIN == 1 || STM))
    rdtime a2
    bleu a1, a0, fail
    bleu a2, a1, fail
    j pass
handler:
    j fail
#else
    j fail
handler:
    csrr t0, mcause
    check t0, 2
    csrr t0, mepc
    la t1, caller
    bne t0, t1, fail
#endif
#elif CASE == 54
    la t0, handler
    csrw mtvec, t0
    csrwi satp, 0
    li t0, 1 << 11
    csrw mstatus, t0
    la t0, supervisor
    csrw mepc, t0
    mret
supervisor:
    li t0, 0x8000100000000001  # Unsupported Sv39, nonzero ASID and PPN
    csrrw t1, satp, t0
    bnez t1, fail
    csrr t1, satp
    bnez t1, fail
    la t0, user
    csrw sepc, t0
    sret
user:
    csrr t1, satp
    j fail
handler:
    csrr t0, mcause
    check t0, 2
    csrr t0, mepc
    la t1, user
    bne t0, t1, fail
#else
#error Unknown regression
#endif
pass:
    li t0, 80
    sb t0, 0(s0)
    sw s3, 0(s2)
    j .
fail:
    li t0, 70
    sb t0, 0(s0)
    sw s3, 0(s2)
    j .
