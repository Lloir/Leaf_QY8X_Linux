.arm
.global _start
_start:
    cpsid if
    mrs r0,cpsr
    bic r0,r0,#0x1f
    orr r0,r0,#0x13
    msr cpsr_c,r0
    dsb
    isb
    mov r0,#0
    mvn r1,#0          @ r1=~0 (DT/appended-dtb)
    mov r2,#0          @ r2=0 -> no atags -> kernel uses APPENDED dtb
    movw r3,#0x4000
    movt r3,#0x0800    @ r3 = 0x08004000 (zImage+appended-dtb)
    bx r3
