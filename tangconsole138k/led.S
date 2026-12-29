.section .text
.global _start
_start:
    li   t0, 1
1:
    csrr t1, mcycle
    srli t1, t1, 19     # 2^19 cycles at 26.25 MHz = 0.02 s
    andi t1, t1, 7
    sll  t2, t0, t1
    csrw 0x800, t2
    j    1b
