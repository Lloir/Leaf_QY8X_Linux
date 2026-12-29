import os
from pathlib import Path
import subprocess
import tempfile
import unittest

LOGGER = Path(__file__).resolve().parents[1] / "rootfs/sd-boot-log.sh"


class SdBootLogTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.sd = self.root / "sd"
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}", TEST_DIR=tmp.name)
        self.stub("mount", '[ "$3" = /dev/mmcblk0p1 ] && [ -f "$TEST_DIR/card-ready" ]')
        self.stub("sleep", 'touch "$TEST_DIR/card-ready"')
        self.stub("dmesg", 'echo "kernel log fixture"')
        self.stub("sync", '[ -s "$1" ]')

    def stub(self, name, body):
        path = self.root / name
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)

    def run_logger(self):
        return subprocess.run(
            ["sh", LOGGER, self.sd], env=self.env, capture_output=True, text=True, timeout=5
        )

    def test_retries_for_delayed_card_and_writes_log(self):
        result = self.run_logger()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("LEAF-LINUX-SD-LOG-OK", result.stdout)
        self.assertIn("kernel log fixture", (self.sd / "LEAF_BOOT.LOG").read_text())

    def test_missing_card_never_writes_to_unmounted_directory(self):
        self.stub("sleep", 'echo "waited" >> "$TEST_DIR/waits"')
        result = self.run_logger()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no FAT card mounted", result.stderr)
        self.assertEqual(len((self.root / "waits").read_text().splitlines()), 5)
        self.assertEqual(list(self.sd.iterdir()), [])

    def test_failed_sync_does_not_report_success(self):
        self.stub("sync", "exit 1")
        result = self.run_logger()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SD logging failed", result.stderr)
        self.assertNotIn("LEAF-LINUX-SD-LOG-OK", result.stdout)
