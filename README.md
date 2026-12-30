# Leaf QY8X Linux

Mainline **Linux running on the Nissan Leaf head unit** (Clarion QY8252NF / QY8X,
Renesas **R-Car M1A / R8A7778**, ARM Cortex-A9, PowerVR SGX540), brought up and
validated in the [`qemu-clarion`](https://github.com/Lloir/qemu-clarion) board
emulator — so the car never has to come apart to iterate.

> 🛟 **Bricked your head unit?** Black screen and it ignores the SD card? See
> **[Recovering a bricked QY8252NF without soldering](docs/RECOVERY_K23.md)**. Confirmed on a real unit.

![Linux console on the Leaf dash](images/qy8-linux-display.png)

*Mainline Linux 6.6.63 drawing its framebuffer console on the head unit's
800×480 display (via the R-Car DU + `simplefb`), plus a raw `/dev/fb0` write.*

## Status

All "working" items are validated in the [`qemu-clarion`](https://github.com/Lloir/qemu-clarion)
emulator (R8A7778 board model); flashing a physical QY8252NF bricked it (see **Flashing**). That unit has since been
[recovered](docs/RECOVERY_K23.md).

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
- **Real-hardware boot path — mainline Linux boots via the *unmodified stock WinCE EBOOT*** (validated
  in the emulator, end-to-end). The stock bootloader loads a hijacked NK2 region, verifies its `SUM4`
  checksum, and jumps straight into `zImage` → `Booting Linux … Machine model: bockw … console [ttySC0]`.
  No bootloader replacement; flashable with the stock SD updater. See **Flashing** below + `docs/REALHW_BOOT_FLASH_PLAN.md`.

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

## Flashing (real hardware)

> 🛑 **This has bricked a real QY8252NF.** The bootloader only starts a recovery card while the
> 512-byte `VEUP` block at NAND `0x100000` is valid and its flag (`0x100010`) is `0x5A`. An earlier
> version of this pipeline shipped an image with that block erased, so the unit ignored every SD
> card. Leaving the bootloader blocks alone is **not** enough to make a bad flash recoverable.
> **Images built before the `nand_guard.py` check existed must not be flashed.**
>
> Linux from flash has never been confirmed on a real unit. Everything here is emulator-tested only.
>
> **Safer:** boot Linux from the SD card with
> [leaf-hu-linux](https://github.com/alexpalyan/leaf-hu-linux), which runs from RAM and leaves the
> stock OS in place. Only consider flashing once that works on your unit. Keep your **stock NAND
> backup** (`nand_<prodid>_<serial>.bin`, exactly as LeafSDTools dumps it).

**How the boot works (so the method makes sense):** the stock bootloader is a standard WinCE **EBOOT**.
At power-on it copies the **NK2** region (NAND `0x1c0000`) verbatim to RAM `0x08000000`, verifies a
**`SUM4`** checksum (a little-endian 32-bit word-sum, header at region `+0x80`: `SUM4` / sum `+0x84` /
size `+0x88`), then — with **MMU and caches off** — jumps to the OS entry at `0x08001000`. We hijack
that: put a tiny ARM **boot-shim** at the entry and a `zImage` (with **appended DTB**) right after it,
inside the NK2 region, and fix the `SUM4`. EBOOT then launches Linux exactly as it would WinCE.

**1. Build the image with the scripts in [QUICKSTART.md](QUICKSTART.md), not by hand** — they refuse to
output an image that a recovery card can't rescue. What they do, starting from *your unit's own* stock
NAND dump so the bootloader and every other region are preserved:
- In the NK2 region (NAND `0x1c0000`): write `boot/shim/leaf-boot-shim.S` (assembled) at `+0x1000`
  (over `nk.exe`'s entry), and `cat zImage boot.dtb` at `+0x4000`.
- `boot.dtb` = the board DTB with `/chosen/bootargs` (e.g. `console=ttySC0,115200 …`).
- Update the `SUM4` **size** (`region+0x88`) to cover shim+zImage+dtb, and recompute the `SUM4` **sum**
  (`region+0x84`) incrementally: `new = orig − Σ(old words changed) + Σ(new words)` (mod 2³²).
- Kernel must fit the NK2 region (`0x1c0000`→AUI `0xac0000` ≈ **9 MB**): use a slim config
  (`patches/kernel/features.config` minus the heavy subsystems) with `CONFIG_ARM_APPENDED_DTB=y`.
- Output a full 64 MiB `nand_<prodid>_<serial>.bin` named for your unit (LeafSDTools matches the name).

**2. Flash on the unit** (via the stock SD updater, no JTAG):
1. Copy `nand_<prodid>_<serial>.bin` to `\SystemSD\` on the SD card.
2. Boot the unit into **LeafSDTools Update Mode**.
3. **Write NAND → ALL OS → START.** (Writes blocks `0x3..0x1fc`, which
   includes the `VEUP` recovery block.)
4. **Do not press Exit Update.** It clears the recovery flag, and Linux cannot set it again. Just switch
   the unit off, take the card out and switch it on. EBOOT loads the hijacked NK2 and boots Linux.

**3. Confirm / debug** (the unit has no accessible UART/JTAG): the init writes a boot log to the SD's
FAT32 partition (`rootfs/leaf-sd-debug-init.sh` → `LEAF_BOOT.LOG` + full dmesg + heartbeat). Pull the
SD and read it on any PC. An empty SD proves nothing: init can look for the card before it is ready.

**Recovery:** with the flag armed, insert the LeafSDTools card, power on, and reflash your stock
`nand_<prodid>_<serial>.bin` via **Write NAND → ALL OS**. If the flag is gone and the
unit ignores the card, ground test pin K23 at power-on: **[docs/RECOVERY_K23.md](docs/RECOVERY_K23.md)**.
No soldering, confirmed on a real QY8252NF.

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
QUICKSTART.md          >>> START HERE: clean checkout -> flashable image, step by step
kernel/qy8_linux.config the exact validated kernel config
scripts/01-build-kernel.sh   build slim zImage + embedded initramfs (in a container)
scripts/02-build-shim.sh     assemble the 52-byte EBOOT boot shim
scripts/03-pack-nand.sh      pack kernel+shim into a COPY of your stock NAND dump
scripts/04-fix-sum4.sh       fill the EBOOT SUM4 checksum, prove SD recovery still works
scripts/lib/nand_guard.py    refuses images that would lock out SD recovery
scripts/lib/pack_nk2.py      the NK2-region packer (does the real work)
scripts/android-auto/        Android Auto (aasdk/openauto) build scripts
boot/                  prebuilt zImage, appended/standalone DTBs, boot shim
patches/kernel/        mainline 6.6.63 patches (SCIF regshift, cyttsp4 DT support)
patches/qemu-clarion/  emulator patches (DU auto-init, SCIF regshift env, TTSP heartbeat)
patches/aasdk/         Android Auto SSL/hotplug fixes
rootfs/                initramfs init (mounts SD, writes LEAF_BOOT.LOG) + busybox notes
dts/qy8.dts            device tree source (memory, SCIF console, simplefb, touch, USB)
docs/                  boot recipe, flash plan, Android Auto, root-cause write-ups
images/                screenshots
```

## Quick start

**→ Follow [`QUICKSTART.md`](QUICKSTART.md)** for the full, reproducible path from a
clean checkout to a flashable image. In short:

```sh
scripts/01-build-kernel.sh                         # build the kernel
scripts/02-build-shim.sh                           # build the boot shim
scripts/03-pack-nand.sh  /path/to/stock-nand.bin   # pack into a copy of your NAND
QEMU=/path/to/qemu-clarion STOCK=/path/to/stock-nand.bin RECOVERY_SD=/path/to/LeafSDTools.img \
  scripts/04-fix-sum4.sh                           # checksum + recovery test -> build/nand-linux.bin
# read "Flashing" above before putting this on a real unit
```

You supply your own `stock-nand.bin` (dump it from your unit — it's also your
recovery backup). No proprietary firmware is distributed in this repo.

## Goal

A custom IVI on the Leaf head unit: **Android Auto + the 360 cameras** as the
must-haves (no radio/GPS). The emulator-first workflow means the physical unit
stays on its stock firmware until each piece actually works.

## Credits / licence

Kernel and emulator patches are GPL-2.0 (same as the projects they modify). The
device tree, scripts, and docs are provided under the MIT licence. This is personal
interoperability / repair work on hardware I own; it contains **no** vendor firmware.
