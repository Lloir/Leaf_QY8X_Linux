#!/usr/bin/env bash
# 04-fix-sum4.sh -- fill in the EBOOT boot-time SUM4 checksum, using the stock
# EBOOT itself (in the qemu-clarion emulator) as the checksum oracle.
#
# Why: the stock EBOOT verifies a "SUM4" checksum over the NK2 region before it
# boots. A bad value gives "[ERROR]N1-00000202 / Flash error" and no boot. The
# checksum is a non-trivial WinCE-ROM sum we don't yet compute offline, so we let
# the real EBOOT compute it for us:
#   pass 1: boot once, scrape the EBOOT's reported  Sum(... C=XXXXXXXX)  from serial
#   pass 2: write C into region+0x84 -> the EBOOT now agrees -> Linux boots
#
#   Usage:  QEMU=/path/to/qemu-clarion scripts/04-fix-sum4.sh
#   Output: build/nand-linux.bin     <-- THE FLASHABLE IMAGE
#
# Needs: a built qemu-clarion (https://github.com/Lloir/qemu-clarion) with the
# clarion-qy8 machine. Set QEMU to its checkout (that contains ./build/qemu-system-arm).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
QEMU="${QEMU:?set QEMU=/path/to/qemu-clarion checkout}"
IMG="$HERE/build/nand-linux-unchecked.bin"
OUT="$HERE/build/nand-linux.bin"
[ -f "$IMG" ] || { echo "run scripts/03-pack-nand.sh first"; exit 1; }
QBIN="$QEMU/build/qemu-system-arm"
[ -x "$QBIN" ] || { echo "no $QBIN -- build qemu-clarion first"; exit 1; }
REGION_SUM_OFF=$((0x1C0084))

cp "$IMG" "$OUT"
run_eboot () {  # $1 = serial logfile
  timeout "${BOOT_SECS:-25}" "$QBIN" -M clarion-qy8,board=ze1,dipsw=1,du-dotclk=33333333 \
    -drive if=pflash,format=raw,file="$OUT" \
    ${SD:+-drive if=sd,format=raw,file="$SD",snapshot=on} \
    ${GLPLUGIN:+-plugin "$GLPLUGIN"} \
    -display none -serial file:"$1" >/dev/null 2>&1 || true
}

echo ">> pass 1: asking the stock EBOOT to compute the SUM4 ..."
run_eboot "$HERE/build/sum4-pass1.log"
C=$(grep -oiE 'C=[0-9A-Fa-f]+' "$HERE/build/sum4-pass1.log" | head -1 | cut -d= -f2)
[ -n "${C:-}" ] || { echo "could not read EBOOT Sum(C=...) -- see build/sum4-pass1.log"; exit 1; }
echo "   EBOOT computed SUM4 = 0x$C"

python3 - "$OUT" "$REGION_SUM_OFF" "$C" <<'PY'
import struct,sys
f,off,c=sys.argv[1],int(sys.argv[2]),int(sys.argv[3],16)
b=bytearray(open(f,'rb').read()); struct.pack_into('<I',b,off,c); open(f,'wb').write(b)
PY

echo ">> pass 2: verifying it boots Linux ..."
run_eboot "$HERE/build/sum4-pass2.log"
if grep -qiE 'Booting Linux|USERSPACE-OK' "$HERE/build/sum4-pass2.log"; then
  echo "OK -- $OUT is flashable (EBOOT -> mainline Linux)."
else
  echo "WARNING: did not see 'Booting Linux' in pass 2 -- check build/sum4-pass2.log"
fi
echo
echo "FLASHABLE IMAGE: $OUT"
