#!/usr/bin/env python3
"""
nand_guard.py -- refuse to produce or flash an image that would lock out SD recovery.

The stock EBOOT only boots a recovery card when the 512-byte "VEUP" block at NAND
0x100000 is valid AND its boot-mode flag (BMF, +0x10) is 0x5A. Without that it boots
the OS region and ignores every card. Stock WinCE can set the flag again; our Linux
cannot. So an image with Linux in it must carry the flag, armed, at all times.

  nand_guard.py --stock stock.bin --image nand-linux.bin [--final]

Exit status 0 = safe, 1 = refused. Both files are only read.
"""
import argparse, struct, sys

NAND_SIZE   = 0x4000000
VEUP        = 0x100000
VEUP_LEN    = 0x200
VEUP_SUM    = 0x100        # 16-bit LE sum of the 0x100 bytes before it
BMF         = 0x10
BMF_ARMED   = 0x5A
REGION      = 0x1C0000     # the only area that may differ from stock
REGION_CAP  = 0x900000


def veup_problem(nand):
    """Return None if SD recovery is armed, else a sentence saying what is wrong."""
    b = nand[VEUP:VEUP + VEUP_LEN]
    if b[:4] != b"VEUP":
        return "the VEUP block at 0x100000 is missing or erased"
    if sum(b[:VEUP_SUM]) & 0xFFFF != struct.unpack_from("<H", b, VEUP_SUM)[0]:
        return "the VEUP block at 0x100000 has a bad checksum"
    if struct.unpack_from("<H", b, BMF)[0] != BMF_ARMED:
        return "the boot-mode flag at 0x100010 is not 0x5A (an 'Exit Update' clears it)"
    return None


def check(stock, image, final=False):
    """Return a list of reasons why this image must not be flashed."""
    bad = []
    for name, data in (("stock dump", stock), ("image", image)):
        if len(data) != NAND_SIZE:
            bad.append(f"{name} is {len(data)} bytes, expected {NAND_SIZE}")
    if bad:
        return bad
    for name, data in (("stock dump", stock), ("image", image)):
        p = veup_problem(data)
        if p:
            bad.append(f"{name}: {p}; SD recovery would not work")
    end = REGION + REGION_CAP
    if image[:REGION] != stock[:REGION]:
        bad.append("image differs from stock below 0x1C0000 (bootloader/config/recovery area)")
    if image[end:] != stock[end:]:
        bad.append("image differs from stock above the OS region")
    if image[REGION + 0x80:REGION + 0x84] != b"SUM4":
        bad.append("SUM4 header is missing from the OS region")
    size = struct.unpack_from("<I", image, REGION + 0x88)[0]
    if not 0 < size <= REGION_CAP:
        bad.append(f"OS region size 0x{size:x} is out of range")
    if final and image[REGION:end] == stock[REGION:end]:
        bad.append("image still contains the stock OS (nothing was packed)")
    return bad


def main():
    ap = argparse.ArgumentParser(description="Check that an image keeps SD recovery alive.")
    ap.add_argument("--stock", required=True)
    ap.add_argument("--image", required=True)
    ap.add_argument("--final", action="store_true", help="also require a packed OS")
    a = ap.parse_args()
    with open(a.stock, "rb") as s, open(a.image, "rb") as i:
        bad = check(s.read(), i.read(), a.final)
    if bad:
        print("REFUSED -- do NOT flash this image:", file=sys.stderr)
        for b in bad:
            print("  * " + b, file=sys.stderr)
        sys.exit(1)
    print("guard OK: SD recovery is armed and only the OS region differs from stock")


if __name__ == "__main__":
    main()
