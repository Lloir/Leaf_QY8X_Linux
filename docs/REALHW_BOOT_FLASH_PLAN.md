# Leaf QY8252NF — real-hardware Linux boot + flash plan (RE findings 2026-12-27)

> 🛑 **This has bricked a real QY8252NF.** The bootloader only starts a recovery card while the
> 512-byte `VEUP` block at NAND `0x100000` is valid and its flag (`0x100010`) is `0x5A`. An earlier
> version of this pipeline shipped an image with that block erased, so the unit ignored every SD
> card. Leaving the bootloader blocks alone is **not** enough to make a bad flash recoverable.
> **Images built before the `nand_guard.py` check existed must not be flashed.**
>
> Linux from flash has never been confirmed on a real unit. Everything here is emulator-tested only.
> Where this plan says "recoverable by reflashing stock", that only holds while the flag is armed.
> See `QUICKSTART.md` for the current steps.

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

## EBOOT dynamic RE progress (2026-12-27)
- EBOOT = standard WinCE EBOOT, runs at **base 0x0** (reset vec 0xea0003fe = b 0x1000; code 0x0..0x16xxx).
  Confirmed by qemu exec trace of the stock boot.
- Boot path (serial): NORM(EVA)>> -> #BL10..#BL18,#BL60 -> "NK2 Header Not Match NorFlash & System SD"
  -> selects **NK2 Load NorFlash Only** (G218ENNI.150). So the launched OS = NorFlash NK2.
- Captured the LIVE decompressed EBOOT from guest RAM: QMP `pmemsave 0 0x40000 eboot_ram.bin` ~15s into
  boot -> leaf-linux-wip/eboot_ram_base0.bin (256KB ARM code; strings "Jumping to image"@0x2106,
  "OEMLaunch"@0x2254, "dwLaunch"@0x2194, "BL14XMNI"@0x20). Disassemble at BASE=0x0.
- WALL: OEMLaunch/the OS jump is NOT string-referenced in the flash-boot path (those printfs are the
  Ethernet-download path), and the code uses base-register addressing (no absolute literal ptrs to the
  strings) -> locating the exact launch addr + r0/r1/r2 + MMU state needs function-level ARM RE, not
  string anchors. Full `-d exec` tracing is too voluminous (8.9GB) to reach the launch.
- NEXT RE options: (a) decompress + parse the NorFlash NK2 region (ECEC/NKOK/SUM4 format from the licence
  work) to get the WinCE NK image structure + entry; (b) pmemsave DDR (0x08000000/0x40000000) AFTER NK
  load to find the NK2 RAM load address + compare vs NorFlash to confirm decompression; (c) gdb-stub
  hardware-breakpoint the first fetch in the NK RAM range to capture dwLaunchAddr + regs.
- KEY SIMPLIFICATION: the Linux shim can be robust to EBOOT's inherited CPU state (it re-inits MMU/caches
  + sets r0/r1/r2 itself), so we may only need (1) the NK2 region format EBOOT accepts, (2) the RAM load
  address, (3) whether EBOOT jumps to the image start vs a header entry. Then: make a valid NK2 whose
  entry is the shim -> shim boots zImage. Avoids needing EBOOT's exact launch-register trace.

## EBOOT RE deeper (2026-12-27, cont.)
- NK2 RAM LOAD ADDRESS = **DDR0 0x08000000** (confirmed via pmemsave after boot: ECEC@0x08000040 mirrors
  NAND 0x40, NKOK@0x0848c398, "Windows CE" strings @0x0807da9a/0x08110802). EBOOT copies NorFlash NK2 ->
  0x08000000 preserving ECEC structure, then processes it. DDR1 (0x40000000) had no NK markers.
- EBOOT SPLIT LAYOUT: code at physical ~0x0 (eboot_ram_base0.bin), but DATA/strings linked at **0x97c00000**
  and it operates on memory via **0xa0000000** uncached DDR0 aliases (0x80000000=cached, 0xa0000000=uncached,
  0x08000000=physical). => string-anchoring fails because code refs data at 0x97c0xxxx (not in the 0x0 dump).
- NK region-handling code @ EBOOT 0x11900: reads halfword at 0x97cc0000 (cmp #0x227e), bl print(0x97c04c8c),
  loops r7=0..7 over sb=0xa0000000 step 0x2000 (8 region headers) calling fn@0x11704; 0x08000000 literal at
  eboot offs 0x11a34 (code) + 0x24088 (data table). This is the thread toward OEMLaunch.
- REMAINING (multi-session): (1) pmemsave 0x97c00000 (data) + 0xa0000000 region views; rebase disasm so
  string/data refs resolve; (2) trace from 0x11900 + the 8-region loop through the ECEC decompress to the
  actual OEMLaunch (get entry + any regs, though shim can be state-robust); (3) build NK2 payload: ECEC-wrap
  (licence-work tooling) a decompressed image whose ROMHDR launch entry = the Linux shim; (4) flash via
  LeafSDTools ALL-OS; (5) SD-debug (rootfs/leaf-sd-debug-init.sh) confirms boot. This is the hardest phase.

## ★ BOOT HANDOFF FULLY RESOLVED (2026-12-27) — via correct link base 0x97c00000
EBOOT is linked at VA **0x97c00000** (mapped to physical 0x0 = eboot_ram_base0.bin). Disassemble the
dump at base 0x97c00000; data/string refs 0x97c0xxxx -> dump offset xxxx.

OEMLaunch @ VA 0x97c07280 (prints EBOOTCFG dwLaunchAddr/dwPhysStart/... then launches):
- raw launch addr = [sp,#0x40]; if 0 -> defaults to **0x80000000|0x1000 = 0x80001000**.
- converts it via FUN_0x97c19c40 (VA->PA: for 0x80000000..0xc0000000 clears bit29 then walks a VA->PA
  table @0x97c119f4) -> **physical** addr in DDR0 (0x80001000 -> phys 0x08001000).
- calls launch helper FUN_0x97c11e14 with r0 = physical entry.

Launch helper 0x97c11e14: D-cache clean+invalidate by set/way; dsb/isb; **SCTLR &= ~(MMU|Icache|Dcache)
(bits 0,12,2)**; invalidate I-cache (c7,c5,0) + TLB (c8,c7,0); then **mov pc, r0** -> OS ENTRY.
=> OS is entered: **MMU OFF, I-cache OFF, D-cache OFF, caches/TLB clean, at the PHYSICAL entry in DDR0**.
This is an IDEAL Linux zImage entry state — the shim needs no cache/MMU teardown.

NK2 load: EBOOT copies NorFlash NK2 -> DDR0 physical **0x08000000** (ECEC@0x08000040 mirrors NAND 0x40),
processes it, extracts the ROMHDR launch addr, calls OEMLaunch. Default entry if launch=0 -> phys 0x08001000.

### => Linux payload design (now concrete)
- Build NK2 whose decompressed/loaded image sits at DDR0 0x08000000, with the boot-shim at a known phys
  offset (e.g. 0x08001000) and ROMHDR launch -> that (or 0 to use the 0x08001000 default).
- Shim (MMU/caches already off): set r0=0, r1=machine-id (or ~0 w/ DT), r2=DTB phys, b zImage. Place
  zImage + DTB at other DDR0 phys offsets (outside the shim); zImage self-relocates/decompresses.
- Remaining: the exact NK2 container EBOOT accepts (ECEC/NKOK/SUM4 + ROMHDR) + whether sections are
  compressed -> trace OEMLaunch's caller (NK2 loader/ROMHDR parse); reuse licence-work ECEC tooling.

## ★★★ COMPLETE BOOT PATH CRACKED (2026-12-27) — in-RAM NK layout confirmed
DRAM dump (ddr0.bin @0x08000000) after EBOOT loads NK:
- 0x08000000: NK image header — reset vec `fe0300ea`(b), "TOC "@0x0c (pTOC ptr 0x7f6fc0), version
  "G118ENNI.150"@0x1c, "TOC2"@0x34, "ECEC"@0x40, part "470-6259-47"@0x50.
- **0x08001000: the OS ENTRY = real decompressed ARM code** (WinCE KernelStart): `bl 0x8001008; b ...;
  msr cpsr_c,#0xd3 (SVC); mcr p15 SCTLR=0 (MMU off); cache clean/inval by set/way; ...`.
=> EBOOT DECOMPRESSES the ECEC NK2 -> executable image at 0x08000000, entry 0x08001000. (It does NOT run
the raw NorFlash bytes; it decompresses them.)

### FULL FLASH-BOOT RECIPE (to boot Linux)
1. Build decompressed NK image bytes to live at phys 0x08000000:
   - [0x08000000] NK header/TOC (reuse the stock layout: reset-vec + TOC/pTOC + version + ECEC marker).
   - [0x08001000] the Linux boot-shim (boot/shim/leaf-boot-shim.S; entered MMU/caches OFF).
   - [0x08008000+] zImage (self-decompressing); [elsewhere, e.g. 0x08800000] the DTB. Packer patches
     ZIMAGE_PHYS/DTB_PHYS into the shim.
2. Compress/wrap into the NK2 ECEC container EBOOT accepts (ECEC header + NKOK + SUM4 word-sums) using the
   licence-work tooling (leaf-ru-tool: cipher*.py, navmulti, wince_rom_decompressor; the compressor side).
   EASIER ALT = HIJACK stock NK2: decompress it, overwrite the 0x08001000 entry with the shim + append
   zImage/DTB as added section(s), recompress, fix SUM4. Keeps a known-valid container.
3. Place into a full 64MiB NAND = [stock bootloader blocks 0-2][modified NK2 region][rest], name
   nand_<prodid>_<serial>.bin.
4. Flash via LeafSDTools "Write NAND -> ALL OS" (no checksum gate, keeps bootloader, recoverable).
5. EBOOT decompresses our NK2 -> 0x08000000, jumps (MMU/caches off) to 0x08001000 = shim -> boots zImage.
6. Linux init (rootfs/leaf-sd-debug-init.sh) writes boot log to SD FAT32 to confirm (+ shim can write a
   raw SD stage-marker before jumping to zImage).
BUILD TOOL TODO: `mkleafnk` packer (decompress stock NK2 -> inject shim+zImage+dtb -> recompress -> SUM4),
then emulator-test (boot EBOOT with the candidate NK2 as NorFlash, confirm shim runs) before real flash.

## NK2 container format pinned (2026-12-27)
- NAND NK2 region @0x1c0040: **ECEC header + SUM4 checksum + COMPRESSED data**. Verified: NAND bytes
  after the ECEC header ("SUM4"@0x1c0080 + sum words) differ ENTIRELY from the decompressed RAM code at
  0x08001000 -> the on-NAND NK2 is compressed; EBOOT decompresses it to 0x08000000/0x08001000.
- ECEC header fields: sig "ECEC"; +0x04,+0x08 = checksum + size (~0x24f0a0 = 2.4MB); then part id
  "470-6259-47" + "GEURX-30-100-100". Compression = WinCE ROM format (LZX) — the licence tooling's
  wince_rom_decompressor DEcompresses it; it is the LZX variant.
- The decompressed NK header @0x08000000: reset vec 0xea0003fe, "TOC "@0x0c + pTOC, version, "ECEC"@0x40.
  Decompressed executable image (entropy ~5.5). ddr0.bin = the full decompressed NK (reuse as the hijack base).

### mkleafnk packer — the remaining engineering (one real hurdle)
Need to emit a NorFlash NK2 = ECEC header + SUM4 + {image whose decompressed entry @0x08001000 is the shim
and that carries zImage+DTB}. Two routes:
  A) **Uncompressed WinCE ROM** — if EBOOT accepts an uncompressed/raw-flagged image (common for WinCE
     EBOOT), build a minimal ROM/TOC with uncompressed sections (shim@0x1000, zImage, dtb) + ECEC header
     (size/cksum) + SUM4. Avoids writing an LZX compressor. VERIFY acceptance in the emulator first.
  B) **LZX compress** — write/port an LZX compressor matching WinCE's ECEC, or reuse any existing WinCE
     ROM builder. Harder.
Test harness: boot EBOOT in qemu-clarion with the candidate NK2 as NorFlash; the shim writes a raw SD
stage-marker (and later boots zImage). Iterate in-emulator before any LeafSDTools flash. SUM4 + ECEC
size/checksum reconciliation reuses the licence tooling (leaf-ru-tool go/: wordSum/SUM4 logic).
STATUS: boot path 100% REd (handoff+layout+format+shim+recipe). Packer = next build phase.

## ★★★★ BOOT PATH EMPIRICALLY VALIDATED IN EMULATOR (2026-12-27) — my code boots via stock EBOOT
PROVEN end-to-end: patched the stock NK2's nk.exe entry with a marker shim and booted it through the
real EBOOT in qemu-clarion. Result: shim ran (`0xDEADBEEF` written to 0x08f00000), no "Flash error".

Key facts (all confirmed):
- NK2 region = NAND 0x1c0000, copied VERBATIM to RAM 0x08000000 (no outer compression). Entry = nk.exe
  @ VBase 0x88000000 / entry RVA 0x1000 => phys 0x08001000 (uncompressed XIP code — directly patchable
  at NAND 0x1c1000).
- EBOOT verifies a checksum before launch: serial `#Read Size=7FAD90, Sum(F=<stored> : C=<computed>)`;
  mismatch -> `[ERROR]N1-00000202` -> "Flash error". Stored field = **"SUM4"@0x1c0080** + sum@0x1c0084
  (LE) + size@0x1c0088 (0x7FAD90).
- **SUM4 = 32-bit little-endian WORD SUM.** Update offline & incrementally for any edit:
  `new_sum = orig_sum - sum(old 32-bit words at edited offsets) + sum(new words)` (mod 2^32).
  Verified == the emulator's computed value. No need to know the exact summed range for local edits.
- EBOOT then copies the region to RAM and jumps MMU-off/caches-off to 0x08001000 (the patched entry).

### mkleafnk build recipe (offline, no device needed to compute)
1. In the NAND image: write the Linux boot-shim at NK2+0x1000 (NAND 0x1c1000) [overwrites nk.exe entry].
2. Append zImage + DTB; set the shim's ZIMAGE/DTB addrs to their RAM phys (0x08000000 + region offset).
3. Update size@0x1c0088 to cover shim+zImage+dtb; recompute SUM4@0x1c0084 incrementally over ALL edits.
4. Full 64MiB NAND -> LeafSDTools "Write NAND ALL OS" (keeps bootloader). SD-debug confirms boot.
SPACE: NK2 region 0x1c0000..AUI 0xac0000 = 0x900000 (9MB) before the nav region. A minimal zImage must
fit in ~9MB (use a slim kernel config), OR place zImage in a spare NAND region and have the shim copy it
(NorFlash is readable by EBOOT; shim can memcpy). First emulator target: slim zImage in-region.

## ★★★★★ LINUX BOOTS VIA STOCK EBOOT (2026-12-27) — END-TO-END VALIDATED IN EMULATOR
Mainline Linux 6.6.63 boots through the UNMODIFIED stock WinCE EBOOT. Serial:
  #BL60 : 55  ->  [0.0] Booting Linux on physical CPU 0x0 / Linux version 6.6.63 /
  OF: fdt: Machine model: bockw / console [ttySC0] enabled / (panic: no rootfs - expected).
Chain: EBOOT loads hijacked NK2 -> verifies SUM4 (ok) -> jumps MMU/caches-off to 0x08001000 (shim)
  -> shim sets r0=0,r1=~0,r2=0,bx 0x08004000 -> zImage (appended DTB) decompresses -> Linux.

### Working recipe (validated)
- Slim kernel: disable BT/USB/MEDIA/SND/MMC/SCSI/DRM etc so zImage+dtb+shim < ~9MB (NK2 region
  0x1c0000..AUI 0xac0000 = 0x900000). CONFIG_ARM_APPENDED_DTB=y. zImage-slim = 8.6MB.
- Append dtb: `cat zImage-slim boot.dtb > zImage-slim-dtb` (boot.dtb has /chosen/bootargs
  "console=ttySC0,115200 ...", dtc-merged). Appended-dtb avoids the decompression-overwrite that a
  separately-placed dtb hit.
- Shim (mk/shim.S, 52B): SVC, dsb/isb, r0=0 r1=~0 r2=0, bx 0x08004000. Entered MMU/caches OFF by EBOOT.
- Assemble NK2 region (NAND 0x1c0000): shim@+0x1000 (nk.exe entry), zImage-slim-dtb@+0x4000, set
  SUM4 size@+0x88 to region extent, SUM4 sum@+0x84 = the LE word-sum (emulator prints C=..; for offline
  use incremental formula over edited words). Full 64MiB NAND = leaf-linux-wip/nk_linux_bootable.bin.
- Flash via LeafSDTools ALL-OS (keeps bootloader). On real HW: EBOOT boots this -> Linux.
REMAINING for a usable unit: embed/attach a rootfs (so no panic) + nail offline SUM4 (no emulator) +
re-add drivers (shim-copy-from-spare-region if the full kernel exceeds ~9MB).
