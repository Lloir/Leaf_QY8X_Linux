# Leaf QY8252NF — real-hardware Linux boot + flash plan (RE findings 2026-12-27)

Goal: get mainline Linux running on the real head unit. User OK'd nuking WinCE (keep bootloader).
Flash method (user's idea): repurpose the existing **leafsdtools / PRGUpdate** SD updater — it already
reads+writes NAND on the unit (no JTAG). De-risks "how do bits get onto the device".

## NAND layout (from ru-dump/nand_18300243_00016328.bin, 64 MiB raw, no OOB)
- `0x00000000`  ARM reset vector `fe 03 00 ea` = `B <early>` -> **EBOOT bootloader at block 0**.
  - `0x20` id string **"BL14XMNI"**; `0x40` "ECEC" header; EBOOT strings @0x21ac,0x2b05.
- `0x00005494`  **`B000FF\x0A`** = WinCE .bin ROMHDR sync -> start of the OS image (NK region).
- "ECEC" headers repeat (0x40, 0x60040, every ~0x60000) = image/chunk/block headers.
- => KEEP block 0 (EBOOT). REPLACE the OS region (from ~0x5494 onward) with Linux.

## The flasher: main_PRGUpdate.exe  (== leafsdtools)
- `leaf-dat8-licence/decompressed-pe/main_PRGUpdate.exe` = **PE32 ARMv4T** (R-Car ARM/WinCE).
  `r74_PRGUpdate.exe` = PE32 **SH-4A** (the R8A7778's second core). ARM one is the one we care about.
- Strings confirm it IS the dump/flash tool from leafsdtools.log:
  `\SystemSD\%c%c%c%c_%02X%02X%02X%02X.bin` (== nand_<model>_<serial>.bin dump name),
  `\SystemSD\dump.bin`, `\SystemSD\sramclear`, "Done. System will be rebooted in %u seconds."
- Log verbs: GetSysInfConfiguration, GetProdSection, Start read/SRAM read/PROD dump/CONF backup, ExitUpdate.

## Stock update/flash flow (from SD Leaf-485-2603-01-full.img, FAT32 p1 \UPDATE\)
- `\UPDATE\UPDATE.DAT` = **8,517,952 B (~8.1MB)** = the OS-region payload that gets flashed.
- `\UPDATE\UPDATE.BAK` = **64,523,984 B (~61.5MB)** = NAND backup taken before/after flashing.
- Also on SD root: `8252_00016328.bin` (64MB NAND image for THIS unit), `AASTART.TXT` (AA boot telemetry).
- So: PRGUpdate reads UPDATE.DAT -> writes NAND OS region (keeps a .BAK). This is the hook to reuse.

## CHECKSUMS / CIPHER — ALREADY SOLVED (don't redo; see [[leaf-fw-decompression]])
- UPDATE.DAT is ECB-encrypted with the **keyless 27-round ARX cipher** (PRGUpdate FUN_000118e8).
  CONFIRMED NOW: encrypt(0)=d6b6a786f2270d56, UPDATE.DAT's last 8 bytes == that (zero-pad), and
  decrypt(head)= plaintext **"UINF" bundle** ("UINF...EXPERIMENTAL AA " — an experimental AA build).
  Working codec: leaf-ru-tool/cipher_fast.py (~69MB/s) + cipher.py (reference, self-test passes).
- UINF bundle = flat concat of **self-checksumming regions**, SUM4 word-sum per region, NO bundle CRC
  (region checksum scheme documented: chunk wordSum @entry+0xc, SUM4 @0x34, etc.).
- => for the UPDATE.DAT route, "modifying checksums" is a solved, scripted step (leaf-ru-tool pipeline
  already decrypts -> patches a region -> fixes SUM4 -> re-encrypts -> splices, validated end-to-end).

## RELEASE AUTOMATION — recommended path (SIMPLEST, no checksums)
**LeafSDTools "Write NAND -> ALL OS" of a raw `nand_<prodid>_<serial>.bin`** (WriteNAND_QY8.cpp,
buf 0x20000). Its ONLY gate is filesize>8192 — **NO checksum/CRC**. "ALL OS" writes NAND blocks
0x3..0x1fc (0x60000..0x3FA0000) and **SKIPS bootloader blocks 0-2** => EBOOT preserved, fully
recoverable by reflashing stock.
- Release tool (open-source, firmware-free): inputs = user's OWN stock NAND dump (supplies bootloader
  blocks 0-2 + recovery) + the built Linux OS-region image; output = a 64MiB `nand_<prodid>_<serial>.bin`
  named from the user's prodid/serial (LeafSDTools builds the expected name via GetProdSection, must match).
  User drops it in \SystemSD\, Write NAND -> ALL OS -> START.
- Alt/"official" path = regenerate a UINF UPDATE.DAT (cipher+SUM4 solved) for the 872RU installer flow.

## DISTRIBUTION BOUNDARY (for public release)
Ship ONLY: the open packaging/builder tool + the Linux image + instructions. Users supply their own
stock NAND backup (bootloader + recovery). Do NOT redistribute Clarion/Nissan blobs (EBOOT, NK,
PRGUpdate.exe, stock NAND). Keep the repo firmware-free (same rule as Lloir/Leaf_QY8X_Linux).

## THE REAL REMAINING UNKNOWN (gates a *bootable* release) + other RE
1. **EBOOT handoff (the gating item)**: disassemble NAND 0x0..~0x5494 (ARMv4T/Thumb, R8A7778, load addr TBD) to find how
   EBOOT loads the OS image + the entry jump (load address, format it expects). => decides the Linux
   boot approach:
   - (a) **Chainload shim** (preferred, keeps EBOOT 100%): place a tiny ARM stub where NK goes; EBOOT
     jumps to it; stub sets up ATAGs/DT (machine id for r8a7778/bockw or a DT blob) and jumps to zImage.
   - (b) Wrap the Linux zImage in the .bin/ROMHDR container EBOOT expects and have it jump to the kernel
     entry with r0=0,r1=machine,r2=atags/dtb — riskier.

## Layout decision (tentative)
- block 0: EBOOT (untouched).  OS region: [chainload shim][DTB][zImage][rootfs or pointer to SD/eMMC].
- rootfs+config on SD (FAT32 vfat) per the SD-card plan; kernel+shim+DTB in NAND.
- DD/instrument cluster stays stock (separate; not this unit).

## Status
Boot/flash architecture mapped (read-only, originals untouched). Emulator (qemu-clarion) remains the
dev vehicle for the kernel/drivers; this plan is for the eventual real-HW deployment. Nothing flashed.

## Real-hardware debug via SD card (no UART/JTAG on the unit)
Two levels of breadcrumbs so a flash attempt is diagnosable from a PC:
1. **Chainload shim (pre-kernel):** before jumping to zImage, write stage-markers to fixed
   SD raw sectors (or a reserved NAND area) — "shim entered", "DT set", "jumping to kernel".
   This catches failures that happen before Linux can mount anything.
2. **Linux init:** `rootfs/leaf-sd-debug-init.sh` — mounts the SD FAT32 and writes
   `LEAF_BOOT.LOG` (version, cmdline, cpu, partitions, full dmesg) + a `LEAF_HEARTBEAT.LOG`.
   If Linux boots at all, the SD tells you exactly how far it got; if the SD stays empty,
   the failure was before Linux (→ read the shim markers).

## Boot handoff status (EBOOT, from NAND RE)
Stock bootloader = standard WinCE **EBOOT** (BL14XMNI.102): loads the OS image from the NAND
NK region, validates it (NKOK + ECEC header + SUM4 checksums — format already cracked during the
licence work), and `OEMLaunch(dwImageStart, dwImageLength, dwLaunchAddr, pRomHdr)`. It explicitly
rejects raw `.nb0`. To boot Linux via a leafsdtools flash: wrap a small ARM Linux-boot shim +
`zImage` + DTB into the NK-region format (correct ECEC/NKOK/SUM4), launch addr = shim entry;
the shim sets up r0/r1/r2 (+ DTB) and jumps to zImage. Remaining RE: EBOOT's exact NK load
(decompress? load address) via disassembly of its NK-load / OEMLaunch path.
