#!/usr/bin/env bash
# 02-build-shim.sh -- assemble the 52-byte boot shim the stock EBOOT jumps to.
# The shim puts the CPU in SVC mode, sets r1=~0 / r2=0 so the kernel uses its
# APPENDED DTB, then branches to the zImage at RAM 0x08004000.
#
#   Output: build/shim.bin
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ENGINE="${ENGINE:-$(command -v podman || command -v docker)}"
[ -n "$ENGINE" ] || { echo "need podman or docker"; exit 1; }
mkdir -p "$HERE/build"
"$ENGINE" run --rm --security-opt label=disable \
  -v "$HERE:/src:ro" -v "$HERE/build:/out" \
  docker.io/library/debian:bookworm-slim bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq binutils-arm-linux-gnueabihf >/dev/null
  cd /tmp
  arm-linux-gnueabihf-as /src/boot/shim/leaf-boot-shim.S -o shim.o
  arm-linux-gnueabihf-objcopy -O binary shim.o /out/shim.bin
  echo "shim: $(wc -c < /out/shim.bin) bytes"
'
echo "built: $HERE/build/shim.bin"
