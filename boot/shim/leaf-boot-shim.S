/* Leaf QY8 Linux boot shim.
 * EBOOT (WinCE) jumps here with MMU OFF, I-cache OFF, D-cache OFF, caches+TLB invalidated,
 * at a physical DDR0 address (default 0x08001000). We only need to set the Linux ARM boot
 * registers and branch to the zImage. zImage + DTB are placed at fixed DDR0 phys addresses
 * (set at image-build time; patched into the constants below).
 */
    .arm
    .section .text.start,"ax"
    .global _start
_start:
    cpsid   if                      @ mask IRQ/FIQ, SVC mode
    mrs     r0, cpsr
    bic     r0, r0, #0x1f
    orr     r0, r0, #0x13           @ SVC
    msr     cpsr_c, r0
    /* MMU/caches already off (EBOOT did it) -- do not re-touch cp15 beyond a barrier */
    dsb
    isb
    /* Linux ARM boot protocol */
    mov     r0, #0                  @ r0 = 0
    ldr     r1, =LINUX_MACHINE_ID   @ r1 = machine id (ignored for pure DT; keep a sane value)
    ldr     r2, =DTB_PHYS_ADDR      @ r2 = physical DTB address
    ldr     pc, =ZIMAGE_PHYS_ADDR   @ jump to zImage entry (self-decompressing)
    .ltorg
/* These three are filled in by the image packer (mkleafnk) at build time: */
    .equ    LINUX_MACHINE_ID,  0xffffffff   /* ~0 = device-tree boot */
    .equ    DTB_PHYS_ADDR,     0x08800000   /* placeholder; packer sets real addr */
    .equ    ZIMAGE_PHYS_ADDR,  0x08008000   /* placeholder; packer sets real addr */
