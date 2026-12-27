# Phase-0 boot hang — ROOT CAUSE FOUND (2026-12-27)

Linux 6.6.63 on qemu-clarion (R8A7778, board=ze0) hangs right after
"SuperH (H)SCI(F) driver initialized" (inside sci_init -> sci_probe -> console setup).
keep_bootcon confirms a REAL hang (not lost output).

## Mechanism (gdb single-step verified)
- kernel_init spins in **sci_poll_put_char** (live VA ~0xc0a0e7a0): `while(!(serial_in(SCxSR)&0x20));`
- The port is SCIF3 @ phys 0xffe43000 (membase ioremap VA 0xffeff000; gva2gpa confirmed),
  type=0x35=PORT_SCIF, compatible "renesas,scif-r8a7778".
- Per-port regmap (ptr at port+0x170 -> 0xc14070e4): SCxSR entry = {offset 0x10, size 16}. CORRECT.
- BUT the read computes `membase + (0x10 << port->regshift)` with **regshift=1** => reads
  membase+0x20 (= phys 0xffe43020 = SCSPTR). Single-step: r3 0xffeff000 -> 0xffeff020, ldrh -> r0=0.
- Emulator (clarion_qy8.c qy8_scif_read) returns SCFSR=TDFE|TEND(0x60) at offset **0x10**, and 0 at
  0x20 (SCSPTR). So the guest reads 0 at +0x20 -> TDFE never set -> infinite poll.

## Why regshift=1
No reg-shift in the DTB (serial@ffe43000 props dumped: compatible/reg/interrupts/clocks/status only).
So regshift=1 is the sci-driver REGTYPE DEFAULT for r8a7778 SCIF in this kernel.
CONFLICT: stock WinCE uses regshift=0 (proven: WinCE boot TX works, i.e. it writes SCFTDR at 0x0c,
not 0x18; the emulator triggers output on a write to 0x0c). So the emulator models the SCIF at
regshift=0 (matches WinCE/real-HW-as-used-by-WinCE), while mainline Linux expects regshift=1.

## FIX OPTIONS (pick when resuming)
1. Make Linux use regshift=0 to match the emulator (preferred; keeps the WinCE/licence emulator intact):
   - Confirm in mainline sci.c where r8a7778 SCIF regshift is set (need kernel source: rebuild via
     leaf-linux-wip/kbuild.sh, or read drivers/tty/serial/sh-sci.c of_match data for "renesas,scif-r8a7778"
     / rcar-gen1-scif). If it's the regtype default (1), either (a) patch sh-sci regtype regshift to 0 for
     this part, or (b) use a DT compatible/overlay that selects a regshift=0 SCIF regtype.
   - Note: mainline sci driver does NOT read a DT "reg-shift" property for sh-sci, so adding one likely
     won't help — verify.
2. OR add a Linux-dev emulator variant (board option) that models SCIF at regshift=1 (0x00,0x08,0x10,
   0x18,0x20...) so Linux works. Do NOT change the default (board=ze0/ze1) SCIF — the licence/WinCE work
   depends on regshift=0. Gate behind a new machine prop (e.g. scif-regshift=1).

## Verify after fix
Boot should pass sci_init and reach the busybox shell (rdinit=/init). Expect the NEXT device probes
(USB EHCI/OHCI @0xffe70000, MMC/SD) may need attention, but the timer/GIC are FINE (IRQs deliver
continuously — earlier "timer stops" hypothesis was WRONG).

## Debug assets
vmlinux extracted from zImage: /tmp scratchpad/ldbg/vmlinux.bin (gzip @zImage 0xf3cc, load base
0xc0008000; note live kernel ran ~offset from this — use live gdb for exact addrs). gdb scripts g*.gdb.
Boot: qemu-clarion -M clarion-qy8,board=ze0 -kernel zImage -dtb qy8.dtb -initrd initramfs.cpio.gz
-append "console=ttySC3,115200 earlycon=scif,mmio16,0xffe43000 rdinit=/init" -nographic -gdb tcp::1234
