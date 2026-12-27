# Leaf QY8X Linux

Mainline **Linux running on the Nissan Leaf head unit** (Clarion QY8252NF / QY8X,
Renesas **R-Car M1A / R8A7778**, ARM Cortex-A9, PowerVR SGX540), brought up and
validated in the [`qemu-clarion`](https://github.com/Lloir/qemu-clarion) board
emulator — so the car never has to come apart to iterate.

![Linux console on the Leaf dash](images/qy8-linux-display.png)

*Mainline Linux 6.6.63 drawing its framebuffer console on the head unit's
800×480 display (via the R-Car DU + `simplefb`), plus a raw `/dev/fb0` write.*

## Status

All "working" items are validated in the [`qemu-clarion`](https://github.com/Lloir/qemu-clarion)
emulator (R8A7778 board model); nothing has been flashed to a physical unit yet.

### ✅ Working

- **Kernel boot** — mainline Linux 6.6.63, ARMv7 / R8A7778, to a shell
- **Serial console** — SCIF / `ttySC0` (regshift fix)
- **Display** — framebuffer console on the 800×480 dash (R-Car DU + `simplefb`) + raw `/dev/fb0`
- **Touch** — Cypress TrueTouch `cyttsp4` (TMA460, I²C): **full bring-up** — bootloader
  handshake → sysinfo parse → operating mode → multitouch `ABS_MT` events on `/dev/input/event0`.
  (Took an emulator I²C-controller fix: the `rcar-i2c` model was dropping the last byte of every
  multi-byte read under Linux's `i2c-rcar` access pattern, corrupting the touch sysinfo.)
- **Video capture surface** — V4L2 `/dev/video0` via the kernel `vivid` test driver, as a stand-in
  input for building/validating the 360 UI in the emulator
- **USB host** — R-Car EHCI + OHCI (`generic-ehci`/`generic-ohci`), root hubs + mass-storage +
  `usb-host` passthrough all work
- **Bluetooth (kernel stack)** — `BT` core + L2CAP/SCO/HCI, RFCOMM/BNEP/HIDP, `hci_vhci`, `hci_uart`,
  `btusb`; BlueZ userspace runs and registers a controller. (Binding the QY8's *actual* BT chip is a
  hardware-ID step.)
- **SD config/data** — FAT32 / `vfat`

### 🟡 Semi-working / in progress

- **Android Auto (wired / AOAP)** — the full open-source head-unit stack (**aasdk + openauto**) is
  built for armhf and runs on the dash. With a real phone passed through, it does the complete
  handshake: **AOAP accessory switch → SSL → service discovery → audio / media / input / sensor /
  video channels → video focus → "start indication."** What it does **not** get is the video stream:
  a modern phone (tested: Pixel 10) completes the whole session (SSL handshake **succeeds** — so
  it is *not* a cert problem) but then sends **no video frames**. Leading suspect is the audio
  services failing (no sound device → `AudioService open status: 1`), which can make AA withhold
  video; cause still under investigation. Fixed a genuine upstream bug along
  the way (aasdk `USBHub` deadlocking under `LIBUSB_HOTPLUG_ENUMERATE`; see
  `patches/aasdk/`). Decode/render software paths (`gstreamer avdec_h264`, `linuxfb`) are in place for
  if/when frames flow. See `docs/ANDROID_AUTO.md`.
- **360 / Around-View-Monitor** — the video *surface* works (`/dev/video0`); real camera input on
  hardware will use `rcar-vin` (r8a7778 is in-tree) fed by the car's AVM ECU.
- **Real-hardware flashing** — path fully reverse-engineered (flash via the stock *LeafSDTools*
  "Write NAND → ALL OS", which has no checksum gate and preserves the bootloader; and the encrypted
  `UPDATE.DAT` package cipher + per-region checksums are already cracked). Still **not bootable on
  hardware**: the EBOOT→Linux handoff (how the stock bootloader enters the OS image) is not yet
  implemented — likely a small chainload shim. See `docs/REALHW_BOOT_FLASH_PLAN.md`.

### ⬜ Not working / not started

- **Android Auto video** — phone sends no frames after a *successful* session; cause under investigation (audio-service failure suspected, not certification)
- **Audio** — no sound device modelled in the emulator
- **Boot on the real unit** — emulator-only so far
- **Radio / GPS / CarPlay** — out of scope by design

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

Touch took four pieces: device-tree support for the platform-data-only `cyttsp4` driver
(`patches/kernel`), a Cypress bootloader-heartbeat in the emulator (`patches/qemu-clarion`, env
`QY8_TTSP_HB=1`), a fix to the emulator's `rcar-i2c` controller that was dropping the final byte of
multi-byte reads (it had been tuned for WinCE, not Linux's `i2c-rcar`), and matching the emulator's
Gen4 touch-report layout to what `cyttsp4` parses — after which taps arrive as `ABS_MT` events.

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
