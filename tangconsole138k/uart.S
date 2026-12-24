.section .text
.global _start
_start:
    li s0, 0x10000000
    li s1, 1
    li a0, '>'
    jal putc
poll:
    csrr t1, mcycle
    srli t1, t1, 19
    andi t1, t1, 7
    sll t2, s1, t1
    csrw 0x800, t2
    lbu t0, 5(s0)
    andi t0, t0, 1
    beqz t0, poll
    lbu a0, 0(s0)
    addi t1, a0, -97
    sltiu t1, t1, 26
    beqz t1, send
    addi a0, a0, -32
send:
    jal putc
    j poll
putc:
    lbu t0, 5(s0)
    andi t0, t0, 32
    beqz t0, putc
    sb a0, 0(s0)
    ret
