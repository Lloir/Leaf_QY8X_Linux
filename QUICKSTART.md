# QUICKSTART — mainline Linux on the Nissan Leaf head unit

This takes you from a clean checkout to a **flashable NAND image that boots mainline
Linux on the QY8X head unit via the stock bootloader** — no soldering, no JTAG, no
bootloader replacement. Every step was validated end-to-end in the `qemu-clarion`
emulator.

> 🛑 **This has bricked a real QY8252NF.** The bootloader only starts a recovery card while the
> 512-byte `VEUP` block at NAND `0x100000` is valid and its flag (`0x100010`) is `0x5A`. An earlier
> version of this pipeline shipped an image with that block erased, so the unit ignored every SD
> card. Leaving the bootloader blocks alone is **not** enough to make a bad flash recoverable.
> **Images built before the `nand_guard.py` check existed must not be flashed.**
>
> Linux from flash has never been confirmed on a real unit. Everything here is emulator-tested only.

## Safer: run Linux from the SD card first

[leaf-hu-linux](https://github.com/alexpalyan/leaf-hu-linux) boots Linux from RAM off the SD card and
leaves the stock OS in place. Its README lists the units it has been tried on. Get that working on your
unit before you think about flashing.

---

## What you need

| Tool | Why | Install |
|------|-----|---------|
| **podman** (or docker) | builds the kernel in a throwaway container | `sudo dnf install podman` / `sudo apt install podman` |
| **python3** | packs the NAND image | already on most systems |
| **qemu-clarion** | the Leaf board emulator — SUM4 oracle + testing | build from [`Lloir/qemu-clarion`](https://github.com/Lloir/qemu-clarion) |
| **LeafSDTools** | dumps + flashes the unit's NAND over SD | on the unit's service SD (`main_PRGUpdate.exe`) |
| **Your stock NAND dump** | the base image to patch (and your recovery backup) | dump it from YOUR unit — see step 0 |

The stock firmware is **not** in this repo and must not be shared — it's proprietary
Clarion/Nissan code. You supply your own dump.

---

## Step 0 — back up your unit (do this first, twice)

Using the service SD + LeafSDTools on the unit, **Read NAND** to a file. Copy it
somewhere safe. This single `~64 MiB` file is:

* the **input** every build below patches, and
* your **recovery image** if anything goes wrong.

Take the dump **before** using Exit Update, or step 3 will refuse it: the recovery flag has to be set.

Keep an image of the LeafSDTools card too (`dd` the whole card). Step 4 needs it.

Call it e.g. `stock-nand.bin`.

---

## Step 1 — build the kernel

```bash
scripts/01-build-kernel.sh
```

Fetches Linux 6.6.63, applies the validated config (`kernel/qy8_linux.config`),
embeds the busybox initramfs from `rootfs/`, and produces:

* `build/zImage` — the slim kernel (~6.6 MiB, fits the bootloader's region cap)
* `build/zImage-dtb` — kernel **with the device tree appended** (what gets flashed)

## Step 2 — build the boot shim

```bash
scripts/02-build-shim.sh        # -> build/shim.bin  (52 bytes)
```

The tiny shim is what the stock EBOOT jumps to; it hands control to the kernel in
the exact CPU state Linux wants (SVC mode, MMU/caches off, appended-DTB).

## Step 3 — pack it into a copy of your NAND

```bash
scripts/03-pack-nand.sh  /path/to/stock-nand.bin
# -> build/nand-linux-unchecked.bin   (your dump is NOT modified)
```

## Step 4 — fix the checksum → flashable image

```bash
QEMU=/path/to/qemu-clarion \
STOCK=/path/to/stock-nand.bin \
RECOVERY_SD=/path/to/LeafSDTools.img \
  scripts/04-fix-sum4.sh
# -> build/nand-linux.bin   (only if every check passes)
```

The stock EBOOT checksums the OS region before booting. This step reads the checksum the EBOOT
computes, writes it into the image, then refuses to output anything unless, in the emulator:

* Linux boots with no card and with an ordinary card;
* the **recovery card still boots** instead of Linux;
* only the OS region differs from your stock dump, and the recovery block is valid and armed;
* the emulator did not change the image (it only ever runs on throwaway snapshots).

## Step 5 — flash it

1. Copy `build/nand-linux.bin` onto the service SD as the unit's NAND image, named
   for your unit, e.g. `nand_<PRODUCTID>_<SERIAL>.bin`.
2. Boot the unit with the service SD, run **LeafSDTools → Write NAND → ALL OS**.
   (ALL OS writes blocks `3..0x1FC`, which includes the `VEUP` recovery block.)
3. **Do NOT press Exit Update.** It clears the recovery flag, and Linux cannot set it again. Just switch
   the unit off.
4. Take the card out and switch the unit on. The stock EBOOT loads the region and jumps into Linux.
   With the flag armed, putting the LeafSDTools card back in and powering on should start LeafSDTools.

> **About the "checksum verify" in LeafSDTools:** a full decompile of
> `main_PRGUpdate.exe` found **no content checksum** in the ALL-OS write path — the
> only gate is a file-size check. So the SUM4-fixed image flashes as-is; no tool
> patch is needed. The checksum you may have hit is the **EBOOT's boot-time SUM4**,
> which step 4 handles. (See `docs/REALHW_BOOT_FLASH_PLAN.md`.)

## Step 6 — confirm it booted (no serial needed)

After flashing, `rootfs/init` mounts the SD card and writes **`LEAF_BOOT.LOG`** to it
(kernel version, uptime, full `dmesg`). Pull the SD, read that file on any PC —
that's your proof-of-boot on the real hardware. A missing log proves nothing: init can look for the
card before it is ready.

---

## Just want to test in the emulator (no hardware)?

```bash
scripts/01-build-kernel.sh && scripts/02-build-shim.sh
scripts/03-pack-nand.sh  /path/to/stock-nand.bin
QEMU=/path/to/qemu-clarion STOCK=/path/to/stock-nand.bin \
  RECOVERY_SD=/path/to/LeafSDTools.img scripts/04-fix-sum4.sh
```

Watch `build/check-nocard.log` — you should see `Booting Linux … LEAF-LINUX-USERSPACE-OK`.

---

## If something goes wrong

* **"N1-00000202 / Flash error" on the unit** → the SUM4 is wrong. Re-run step 4.
* **"N1-00000201"** → the region is too big (zImage > ~9 MiB). Slim the kernel.
* **Black screen / no boot** → insert the LeafSDTools card, power on, and re-flash your
  `stock-nand.bin` (step 0).
* **The LeafSDTools card is ignored** → the recovery flag is gone. See [docs/RECOVERY_K23.md](docs/RECOVERY_K23.md).
* **Nothing on the SD log** → the kernel booted but couldn't mount the card; the unit
  may still be up. This is the current edge of real-hardware bring-up.
