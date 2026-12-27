# QY8 Linux — BOOTS TO SHELL (2026-12-27) ✓

Mainline Linux 6.6.63 reaches an interactive busybox shell on qemu-clarion (R8A7778, board=ze0).

## Working boot command
cd /srv/storage/upload/qemu-clarion
./build/qemu-system-arm -M clarion-qy8,board=ze0,dipsw=1,du-dotclk=33333333 \
  -kernel /srv/storage/upload/leaf-linux-wip/zImage-booted-6.6.63 \
  -dtb    /srv/storage/upload/leaf-linux-wip/qy8.dtb \
  -initrd /srv/storage/upload/leaf-linux-wip/initramfs-arm-booted.cpio.gz \
  -append "console=ttySC0,115200 earlycon=scif,mmio16,0xffe43000 rdinit=/init ignore_loglevel" \
  -nographic
(do NOT set QY8_SCIF_SHIFT — the fix is kernel-side; the emulator stays regshift=0 for WinCE/licence)

## The three fixes that got us here
1. KERNEL: sh-sci.c force PORT_SCIF regshift=0 (sh-sci-regshift0.patch) — the SCIF console was
   reading SCFSR at the wrong offset (regshift=1 -> +0x20) causing an infinite poll in sci_poll_put_char.
2. INITRAMFS: the busybox was x86-64 (built in the amd64 container) -> ENOEXEC. Rebuilt with a
   cross-compiled static ARM (EABI5) busybox 1.36.1.
3. CONSOLE: the enabled SCIF (serial@ffe43000) registers as ttySC0 (no serialN alias), so use
   console=ttySC0 (was ttySC3 -> /dev/console couldn't open -> init had no tty -> panic).

## Remaining (cosmetic / next)
- sh_mmcif ffe4e000.mmc "Timeout waiting for ... CMDx" every ~10s = unmodeled MMC controller probe;
  harmless. Disable the mmc nodes in the DTB to silence, or model SDHI.
- "can't access tty; job control turned off" = expected for a bare initramfs shell.
- Next real bring-up: display (DU/simplefb), touch, then AA/AVM video path.

## Artifacts
zImage-booted-6.6.63, initramfs-arm-booted.cpio.gz, qy8.dtb, sh-sci-regshift0.patch,
kwork/ (full kernel source tree 6.6.63 with the patch, rebuildable), busybox-armhf-static.
