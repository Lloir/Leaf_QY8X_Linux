# QUICKSTART — mainline Linux on the Nissan Leaf head unit

This takes you from a clean checkout to a **flashable NAND image that boots mainline
Linux on the QY8X head unit via the stock bootloader** — no soldering, no JTAG, no
bootloader replacement. Every step was validated end-to-end in the `qemu-clarion`
emulator.

> ⚠️ **Flashing a head unit can brick it.** Always keep your original NAND dump as a
> recovery backup (step 0). The flow only writes the OS blocks; the bootloader blocks
> (0–2) are left intact, so a bad OS image is recoverable by re-flashing the stock one.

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
* your **recovery image** if anything goes wrong (just flash it back).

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
QEMU=/path/to/qemu-clarion  SD=/path/to/service-sd.img  scripts/04-fix-sum4.sh
# -> build/nand-linux.bin   <-- THE FLASHABLE IMAGE
```

The stock EBOOT checksums the OS region before booting. This step boots the image
once in the emulator, reads the checksum the EBOOT computes, writes it back, and
verifies Linux boots. (`SD=` is optional — only used so the emulated unit has a card.)

## Step 5 — flash it

1. Copy `build/nand-linux.bin` onto the service SD as the unit's NAND image, named
   for your unit, e.g. `nand_<PRODUCTID>_<SERIAL>.bin`.
2. Boot the unit with the service SD, run **LeafSDTools → Write NAND → ALL OS**.
   (ALL OS writes blocks `3..0x1FC` — it leaves the bootloader blocks `0–2` alone,
   which is why a bad OS is recoverable.)
3. Reboot. The stock EBOOT loads the region and jumps straight into Linux.

> **About the "checksum verify" in LeafSDTools:** a full decompile of
> `main_PRGUpdate.exe` found **no content checksum** in the ALL-OS write path — the
> only gate is a file-size check. So the SUM4-fixed image flashes as-is; no tool
> patch is needed. The checksum you may have hit is the **EBOOT's boot-time SUM4**,
> which step 4 handles. (See `docs/REALHW_BOOT_FLASH_PLAN.md`.)

## Step 6 — confirm it booted (no serial needed)

After flashing, `rootfs/init` mounts the SD card and writes **`LEAF_BOOT.LOG`** to it
(kernel version, uptime, full `dmesg`). Pull the SD, read that file on any PC —
that's your proof-of-boot on the real hardware.

---

## Just want to test in the emulator (no hardware)?

```bash
scripts/01-build-kernel.sh && scripts/02-build-shim.sh
scripts/03-pack-nand.sh  /path/to/stock-nand.bin
QEMU=/path/to/qemu-clarion  scripts/04-fix-sum4.sh   # boots Linux in step 4's pass 2
```

Watch `build/sum4-pass2.log` — you should see `Booting Linux … LEAF-LINUX-USERSPACE-OK`.

---

## If something goes wrong

* **"N1-00000202 / Flash error" on the unit** → the SUM4 is wrong. Re-run step 4.
* **"N1-00000201"** → the region is too big (zImage > ~9 MiB). Slim the kernel.
* **Black screen / no boot** → re-flash your `stock-nand.bin` (step 0) to recover.
* **Nothing on the SD log** → the kernel booted but couldn't mount the card; the unit
  may still be up. This is the current edge of real-hardware bring-up.
