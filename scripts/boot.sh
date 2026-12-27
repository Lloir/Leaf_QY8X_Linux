#!/bin/sh
# Boot mainline Linux on the Clarion QY8 (Nissan Leaf) head-unit emulator.
# Requires the patched qemu-clarion (see patches/qemu-clarion).
QC=${QC:-$HOME/qemu-clarion}
HERE=$(cd "$(dirname "$0")/.." && pwd)
QY8_DU_AUTOINIT=1 QY8_TTSP_HB=1 \
"$QC/build/qemu-system-arm" -M clarion-qy8,board=ze1,dipsw=1,du-dotclk=33333333 \
  -kernel "$HERE/boot/zImage" \
  -dtb    "$HERE/boot/qy8-touch.dtb" \
  -initrd "$HERE/boot/initramfs.cpio.gz" \
  -append "console=ttySC0,115200 earlycon=scif,mmio16,0xffe43000 rdinit=/init ignore_loglevel" \
  -serial mon:stdio -display none
# For the framebuffer console on the dash, grab a frame with QMP `screendump`.
# QY8_DU_AUTOINIT=1 = emulate the bootloader lighting the panel (simplefb handover).
# QY8_TTSP_HB=1     = emit the Cypress bootloader heartbeat the cyttsp4 driver waits for.
