#!/usr/bin/env python3
"""Synthetic tests for nand_guard.py (no firmware needed): python3 tests/test_nand_guard.py"""
import os, struct, sys, unittest
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts", "lib"))
import nand_guard as g


def veup(bmf=0x5A):
    b = bytearray(b"\xff" * g.VEUP_LEN)
    b[:4] = b"VEUP"
    struct.pack_into("<H", b, g.BMF, bmf)
    struct.pack_into("<H", b, g.VEUP_SUM, sum(b[:g.VEUP_SUM]) & 0xFFFF)
    return b


def nand():
    n = bytearray(b"\xff" * g.NAND_SIZE)
    n[g.VEUP:g.VEUP + g.VEUP_LEN] = veup()
    n[g.REGION + 0x80:g.REGION + 0x84] = b"SUM4"
    struct.pack_into("<I", n, g.REGION + 0x88, 0x1000)
    return n


class Guard(unittest.TestCase):
    def setUp(self):
        self.stock = nand()
        self.img = bytearray(self.stock)
        self.img[g.REGION + 0x1000] = 0

    def bad(self):
        return g.check(self.stock, self.img, final=True)

    def test_good(self):
        self.assertEqual(self.bad(), [])

    def test_erased_veup(self):          # the image that bricked a real unit
        self.img[g.VEUP:g.VEUP + g.VEUP_LEN] = b"\xff" * g.VEUP_LEN
        self.assertTrue(any("missing or erased" in b for b in self.bad()))

    def test_flag_cleared(self):         # after Exit Update
        self.img[g.VEUP:g.VEUP + g.VEUP_LEN] = veup(0xFFFF)
        self.assertTrue(any("not 0x5A" in b for b in self.bad()))

    def test_flag_without_checksum(self):
        self.img[g.VEUP + 0x20] = 0
        self.assertTrue(any("bad checksum" in b for b in self.bad()))

    def test_bootloader_changed(self):
        self.img[0x100] = 0
        self.assertTrue(self.bad())

    def test_changed_after_os_region(self):
        self.img[g.REGION + g.REGION_CAP] = 0
        self.assertTrue(self.bad())

    def test_short_dump(self):
        self.img = self.img[:-1]
        self.assertTrue(self.bad())

    def test_nothing_packed(self):
        self.img = bytearray(self.stock)
        self.assertTrue(self.bad())


if __name__ == "__main__":
    unittest.main()
