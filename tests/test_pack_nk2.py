import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts/lib"))
from pack_nk2 import write_image


class OutputTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.stock = self.root / "stock.bin"
        self.stock.write_bytes(b"stock")
        self.out = self.root / "candidate.bin"

    def test_refuses_to_overwrite_stock_or_its_aliases(self):
        hardlink = self.root / "hardlink"
        symlink = self.root / "symlink"
        os.link(self.stock, hardlink)
        symlink.symlink_to(self.stock)
        for out in (self.stock, hardlink, symlink):
            with self.subTest(out=out), self.assertRaises(OSError):
                write_image(out, self.stock, b"candidate")
        self.assertEqual(self.stock.read_bytes(), b"stock")
        self.assertTrue(symlink.is_symlink())

    def test_failed_write_does_not_publish_or_damage_previous_output(self):
        for previous in (None, b"previous candidate"):
            with self.subTest(previous=previous):
                if previous is not None:
                    self.out.write_bytes(previous)
                expected_paths = set(self.root.iterdir())
                with patch("pack_nk2.os.fsync", side_effect=OSError("disk failure")):
                    with self.assertRaisesRegex(OSError, "disk failure"):
                        write_image(self.out, self.stock, b"candidate")
                self.assertEqual(set(self.root.iterdir()), expected_paths)
                if previous is not None:
                    self.assertEqual(self.out.read_bytes(), previous)

    def test_success_replaces_previous_output(self):
        self.out.write_bytes(b"previous candidate")
        write_image(self.out, self.stock, b"candidate")
        self.assertEqual(self.out.read_bytes(), b"candidate")
        self.assertEqual(self.stock.read_bytes(), b"stock")
