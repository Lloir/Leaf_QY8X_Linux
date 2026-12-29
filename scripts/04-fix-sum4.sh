#!/usr/bin/env bash
# 04-fix-sum4.sh -- fill in the EBOOT boot-time SUM4 checksum, then PROVE that the
# image still boots a recovery card before calling it flashable.
#
# The stock EBOOT verifies a "SUM4" checksum over the OS region. We don't compute it
# offline, so the EBOOT itself (in the qemu-clarion emulator) is the oracle.
#
#   Usage:  QEMU=/path/to/qemu-clarion STOCK=/path/to/stock-nand.bin \
#           RECOVERY_SD=/path/to/LeafSDTools.img  scripts/04-fix-sum4.sh
#   Output: build/nand-linux.bin     (only written if EVERY check passes)
#
# The emulator always runs on throwaway snapshots. It must never open the image for
# writing: an emulated unit changes its own flash, and an earlier version of this
# script shipped an image whose recovery block had been erased that way. That image
# bricked a real QY8252NF.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
QEMU="${QEMU:?set QEMU=/path/to/qemu-clarion checkout}"
STOCK="${STOCK:?set STOCK=/path/to/your stock NAND dump}"
RECOVERY_SD="${RECOVERY_SD:?set RECOVERY_SD=/path/to/LeafSDTools card image (recovery must be proven)}"
BOARD="${BOARD:-ze0}"
SECS="${BOOT_SECS:-45}"
B="$HERE/build"
IMG="$B/nand-linux-unchecked.bin"
OUT="$B/nand-linux.bin"
GUARD="$HERE/scripts/lib/nand_guard.py"
QBIN="$QEMU/build/qemu-system-arm"
[ -f "$IMG" ]         || { echo "run scripts/03-pack-nand.sh first"; exit 1; }
[ -x "$QBIN" ]        || { echo "no $QBIN -- build qemu-clarion first"; exit 1; }
[ -f "$RECOVERY_SD" ] || { echo "no such card image: $RECOVERY_SD"; exit 1; }

# A failed run must not leave an older image behind that looks flashable.
rm -f "$OUT" "$OUT.sha256"
WORK="$(mktemp -d "$B/check.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
CAND="$WORK/candidate.bin"
cp "$IMG" "$CAND"; chmod u+w "$CAND"

fail () { echo "REFUSED: $*" >&2; echo "No flashable image was written." >&2; exit 1; }

# boot <name> <dipsw> <stop-pattern> [card] : serial log goes to build/check-<name>.log
boot () {
  local log="$B/check-$1.log" sd=() pid i
  [ -z "${4:-}" ] || sd=(-drive "if=sd,index=0,format=raw,file=$4,snapshot=on")
  : > "$log"
  timeout -k 3 "$SECS" "$QBIN" -M "clarion-qy8,board=$BOARD,dipsw=$2,du-dotclk=33333333" \
    -drive "if=pflash,format=raw,file=$CAND,snapshot=on" "${sd[@]}" \
    -display none -serial "file:$log" >"$WORK/$1.qemu" 2>&1 &
  pid=$!
  for ((i = 0; i < SECS; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    if grep -aqE "$3" "$log"; then sleep 1; break; fi
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

python3 "$GUARD" --stock "$STOCK" --image "$CAND" --final || fail "packed image is unsafe"

echo ">> asking the stock EBOOT for the SUM4 (no card, throwaway snapshot) ..."
boot sum4 1 'Sum\(F=[0-9A-Fa-f]+ : C=[0-9A-Fa-f]+\)'
C=$(grep -aoE 'C=[0-9A-Fa-f]+\)' "$B/check-sum4.log" | tail -1 | tr -d 'C=)' || true)
[ -n "$C" ] || fail "no Sum(... C=...) from the EBOOT, see build/check-sum4.log"
echo "   SUM4 = 0x$C"
python3 - "$CAND" "$C" <<'PY'
import struct, sys
if len(sys.argv) < 3:
    sys.exit("Error: missing arguments")
try:
    checksum = int(sys.argv[2], 16)
except ValueError as e:
    sys.exit(f"Error: invalid hex checksum '{sys.argv[2]}': {e}")
if checksum > 0xFFFFFFFF:
    sys.exit(f"Error: checksum 0x{checksum:x} exceeds 32-bit limit")
try:
    with open(sys.argv[1], "r+b") as f:
        f.seek(0x1C0084)
        f.write(struct.pack("<I", checksum))
except IOError as e:
    sys.exit(f"Error: cannot write to {sys.argv[1]}: {e}")
PY
BEFORE=$(sha256sum < "$CAND")

# SD cards must be a power-of-two size in QEMU; pad sparse copies, never the original.
cp --sparse=always "$RECOVERY_SD" "$WORK/recovery.img"; chmod u+w "$WORK/recovery.img"
want=$((4 << 30)); have=$(stat -c %s "$WORK/recovery.img")
while [ "$want" -lt "$have" ]; do want=$((want * 2)); done
truncate -s "$want" "$WORK/recovery.img"
truncate -s 4G "$WORK/blank.img"

echo ">> checking Linux boot and SD recovery (three boots at once) ..."
boot nocard   7 'USERSPACE-OK' &
boot blank    7 'USERSPACE-OK' "$WORK/blank.img" &
boot recovery 7 'Booting Linux|>>Load:' "$WORK/recovery.img" &
wait

grep -aq 'USERSPACE-OK' "$B/check-nocard.log" || fail "Linux did not boot without a card"
grep -aq 'USERSPACE-OK' "$B/check-blank.log"  || fail "Linux did not boot with an ordinary card"
grep -aq 'BMF=5a' "$B/check-recovery.log" && grep -aq '>>Load:' "$B/check-recovery.log" \
  || fail "the recovery card did NOT boot -- flashing this could brick the unit"
! grep -aq 'Booting Linux' "$B/check-recovery.log" || fail "the recovery card was ignored"
[ "$BEFORE" = "$(sha256sum < "$CAND")" ] || fail "the emulator modified the image"
python3 "$GUARD" --stock "$STOCK" --image "$CAND" --final || fail "final image is unsafe"

mv "$CAND" "$OUT"
( cd "$B" && sha256sum nand-linux.bin > nand-linux.bin.sha256 )
cat <<TXT

PASSED IN THE EMULATOR: $OUT
  Boot Linux from the SD card first (nothing gets flashed): see QUICKSTART "Safer".
  If you do flash it, do NOT press Exit Update in LeafSDTools afterwards. That clears
  the recovery flag, and Linux cannot set it again. Just switch the unit off.
TXT
