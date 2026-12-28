#!/usr/bin/env bash
# 03-pack-nand.sh -- pack the built kernel+shim into a COPY of your stock NAND dump.
#
#   Usage:  scripts/03-pack-nand.sh  /path/to/your-stock-nand.bin
#
#   Input :  your full ~64 MiB NAND dump (NEVER modified; keep it as your recovery backup)
#   Output:  build/nand-linux-unchecked.bin   (still needs the SUM4 fix -> step 04)
#
# The stock dump is NOT in this repo and must never be published (proprietary
# Clarion/Nissan firmware). You dump it from YOUR unit with LeafSDTools (Read NAND).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
NAND="${1:?usage: 03-pack-nand.sh /path/to/stock-nand.bin}"
[ -f "$HERE/build/zImage-dtb" ] || { echo "run scripts/01-build-kernel.sh first"; exit 1; }
[ -f "$HERE/build/shim.bin"   ] || { echo "run scripts/02-build-shim.sh first"; exit 1; }

python3 "$HERE/scripts/lib/pack_nk2.py" \
  --nand   "$NAND" \
  --shim   "$HERE/build/shim.bin" \
  --kernel "$HERE/build/zImage-dtb" \
  --out    "$HERE/build/nand-linux-unchecked.bin"
echo "next: STOCK=$NAND RECOVERY_SD=/path/to/LeafSDTools.img scripts/04-fix-sum4.sh"
