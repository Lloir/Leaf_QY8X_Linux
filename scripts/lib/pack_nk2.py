#!/usr/bin/env python3
"""
pack_nk2.py  --  hijack the stock WinCE NK2 region of a Leaf QY8X NAND dump so the
                 stock EBOOT boots mainline Linux instead of WinCE.

The stock Clarion EBOOT copies the NK2 region from NAND verbatim to RAM 0x08000000
and jumps to (region + 0x1000) with the MMU and caches OFF -- an ideal entry state
for a raw ARM kernel. We exploit that:

  NAND region 0x1C0000  ==  RAM 0x08000000
    +0x0000 .. +0x1000   WinCE ROM header area (left intact enough for EBOOT)
    +0x1000              <- boot shim      (RAM 0x08001000, the EBOOT jump target)
    +0x4000              <- zImage+DTB     (RAM 0x08004000, shim branches here)
    +0x0080 "SUM4"       EBOOT boot-time checksum magic
    +0x0084  <sum>       checksum value  (filled in later by the SUM4 oracle pass)
    +0x0088  <size>      number of bytes EBOOT copies+checksums  (we set this)

This script does everything EXCEPT compute the final SUM4 value (that is done by
scripts/04-fix-sum4.sh, which uses the emulator's own EBOOT as an oracle).

It never modifies the input dump; it writes a new file.
"""
import argparse, struct, sys, os
from pathlib import Path
from tempfile import NamedTemporaryFile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nand_guard

REGION      = 0x1C0000     # NK2 region offset in the 64 MiB NAND dump
SHIM_OFF    = 0x1000       # shim entry   (EBOOT jumps here  = RAM 0x08001000)
KERNEL_OFF  = 0x4000       # zImage+dtb   (shim branches here = RAM 0x08004000)
SUM4_MAGIC  = 0x80         # "SUM4" magic, relative to REGION
SUM4_VALUE  = 0x84         # checksum word
SUM4_SIZE   = 0x88         # size word
REGION_CAP  = 0x900000     # EBOOT refuses a region larger than ~9 MiB (N1-00000201)


def write_image(out, stock, image):
    if out.is_symlink() or (out.exists() and not out.is_file()):
        raise OSError("output must be a regular file, not a symlink")
    if out.exists() and out.samefile(stock):
        raise OSError("output must not refer to the stock NAND dump")

    temp = None
    try:
        with NamedTemporaryFile(dir=out.parent, prefix=f".{out.name}.", delete=False) as f:
            temp = Path(f.name)
            f.write(image)
            f.flush()
            os.fsync(f.fileno())
        temp.replace(out)
    finally:
        if temp is not None:
            temp.unlink(missing_ok=True)


def main():
    ap = argparse.ArgumentParser(description="Pack mainline Linux into the stock NK2 region.")
    ap.add_argument("--nand",   required=True, help="stock 64 MiB NAND dump (read-only input)")
    ap.add_argument("--shim",   required=True, help="boot shim binary (scripts/02-build-shim.sh)")
    ap.add_argument("--kernel", required=True, help="zImage with appended DTB (cat zImage dtb)")
    ap.add_argument("--out",    required=True, help="output NAND image (needs SUM4 fix next)")
    a = ap.parse_args()

    try:
        nand = bytearray(open(a.nand, "rb").read())
    except FileNotFoundError:
        sys.exit(f"error: NAND dump not found: {a.nand}")
    except IOError as e:
        sys.exit(f"error: cannot read NAND dump: {e}")
    except MemoryError:
        sys.exit("error: NAND dump too large (insufficient memory)")

    stock = bytes(nand)

    try:
        shim = open(a.shim, "rb").read()
    except FileNotFoundError:
        sys.exit(f"error: shim not found: {a.shim}")
    except IOError as e:
        sys.exit(f"error: cannot read shim: {e}")

    try:
        kernel = open(a.kernel, "rb").read()
    except FileNotFoundError:
        sys.exit(f"error: kernel not found: {a.kernel}")
    except IOError as e:
        sys.exit(f"error: cannot read kernel: {e}")

    if len(nand) != nand_guard.NAND_SIZE:
        sys.exit(f"error: NAND dump is {len(nand)} bytes; expected a full 64 MiB dump")
    problem = nand_guard.veup_problem(nand)
    if problem:
        sys.exit(f"error: {problem}.\n"
                 "Linux built on this dump would lock you out of SD recovery. Take a fresh\n"
                 "dump with LeafSDTools (Read NAND), before using Exit Update.")
    if len(shim) > KERNEL_OFF - SHIM_OFF:
        sys.exit("error: shim is too big and would overlap the kernel")

    payload_end = KERNEL_OFF + len(kernel)
    size = (payload_end + 0xFFF) & ~0xFFF          # round up to a page
    if size > REGION_CAP:
        sys.exit(f"error: payload 0x{size:x} > EBOOT region cap 0x{REGION_CAP:x} "
                 f"(zImage too big -- slim the kernel; see kernel/qy8_linux.config)")

    nand[REGION+SHIM_OFF   : REGION+SHIM_OFF  +len(shim)]   = shim
    nand[REGION+KERNEL_OFF : REGION+KERNEL_OFF+len(kernel)] = kernel

    if nand[REGION+SUM4_MAGIC:REGION+SUM4_MAGIC+4] != b"SUM4":
        sys.exit("error: SUM4 magic not found at region+0x80 -- is this a Leaf QY8X NAND dump?")

    struct.pack_into("<I", nand, REGION+SUM4_SIZE, size)

    bad = nand_guard.check(stock, nand, final=True)
    if bad:
        sys.exit("error: refusing to write an unsafe image:\n  " + "\n  ".join(bad))

    try:
        write_image(Path(a.out), Path(a.nand), nand)
    except IOError as e:
        sys.exit(f"error: cannot write {a.out}: {e}")

    print(f"packed: shim={len(shim)}B kernel={len(kernel)}B region_size=0x{size:x}")
    print(f"wrote {a.out}  ({len(nand)} bytes)")
    print("next: run scripts/04-fix-sum4.sh to fill in the SUM4 checksum (makes it bootable)")

if __name__ == "__main__":
    main()
