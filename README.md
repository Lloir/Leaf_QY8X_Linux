# Leaf QY8X Linux

Mainline **Linux running on the Nissan Leaf head unit** (Clarion QY8252NF / QY8X,
Renesas **R-Car M1A / R8A7778**, ARM Cortex-A9, PowerVR SGX540), brought up and
validated in the [`qemu-clarion`](https://github.com/Lloir/qemu-clarion) board
emulator — so the car never has to come apart to iterate.

![Linux console on the Leaf dash](images/qy8-linux-display.png)

*Mainline Linux 6.6.63 drawing its framebuffer console on the head unit's
800×480 display (via the R-Car DU + `simplefb`), plus a raw `/dev/fb0` write.*

## Status

| Component | State |
|-----------|-------|
| Kernel boot (ARMv7, R8A7778) to a shell | ✅ working |
| Serial console (SCIF / `ttySC0`) | ✅ working |
| Display — framebuffer console on the dash (R-Car DU + `simplefb`) | ✅ working |
| SD config/data (FAT32 / `vfat`) | ✅ supported |
| Touch (Cypress TrueTouch / `cyttsp4`, I²C) | 🟡 driver integrates + registers an input device; full operating-mode startup needs more emulator sysinfo modelling |
| 360 / Around-View-Monitor + Android Auto video | ⬜ needs an emulated R-Car VIN capture + synthetic camera (and a VPU5HD decoder for AA) |

## What it took (the interesting bits)

Three fixes turned a dark, silent board into a booting Linux system with a console
on the dash:

1. **SCIF `regshift`** (`patches/kernel`) — the serial console hung forever in
   `sci_poll_put_char` because mainline reads the SCIF status register at the wrong
   offset for this part. Force `regshift = 0` for the R8A7778 SCIF.
2. **Static ARM initramfs** — a cross-built static `busybox` (the obvious amd64
   build gives `ENOEXEC` on ARM), and `console=ttySC0` (the enabled SCIF registers
   as line 0, so `/dev/console` must point at `ttySC0` or init panics with no tty).
3. **Display via `simplefb`** — real-hardware-aligned: the stock bootloader lights
   the panel and Linux inherits the framebuffer. The emulator patch
   (`patches/qemu-clarion`, env `QY8_DU_AUTOINIT=1`) simulates that bootloader DU
   programming so a `simplefb` node (`dts/qy8.dts`) renders `fbcon` on the dash.

Touch adds device-tree support to the platform-data-only `cyttsp4` driver
(`patches/kernel`) and a Cypress bootloader-heartbeat to the emulator
(`patches/qemu-clarion`, env `QY8_TTSP_HB=1`).

## Layout

```
patches/kernel/        mainline 6.6.63 patches (SCIF regshift, cyttsp4 DT support)
patches/qemu-clarion/  emulator patches (DU auto-init, SCIF regshift env, TTSP heartbeat)
dts/qy8.dts            device tree (memory @0x40000000, SCIF console, simplefb, touch)
rootfs/                initramfs init script + how to build a static ARM busybox
scripts/               kbuild.sh (kernel build), boot.sh, make-initramfs.sh
boot/                  prebuilt zImage, DTBs, initramfs (ready to boot)
docs/                  boot recipe, root-cause write-ups, project plan
images/                screenshots
```

## Quick start

```sh
# 1) build & patch qemu-clarion  (apply patches/qemu-clarion/*.patch, then meson/ninja)
# 2) (optional) rebuild the kernel: see scripts/kbuild.sh + apply patches/kernel/*.patch
# 3) boot it:
QC=/path/to/qemu-clarion ./scripts/boot.sh
```

## Goal

A custom IVI on the Leaf head unit: **Android Auto + the 360 cameras** as the
must-haves (no radio/GPS). The emulator-first workflow means the physical unit
stays on its stock firmware until each piece actually works.

## Credits / licence

Kernel and emulator patches are GPL-2.0 (same as the projects they modify). The
device tree, scripts, and docs are provided under the MIT licence. This is personal
interoperability / repair work on hardware I own; it contains **no** vendor firmware.
