#!/usr/bin/env bash
# 02-build-shim.sh -- assemble the 52-byte boot shim the stock EBOOT jumps to.
# The shim puts the CPU in SVC mode, sets r1=~0 / r2=0 so the kernel uses its
# APPENDED DTB, then branches to the zImage at RAM 0x08004000.
#
#   Output: build/shim.bin
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ENGINE="${ENGINE:-$(command -v podman || command -v docker)}"
mkdir -p "$HERE/build"
"$ENGINE" run --rm -v "$HERE":/src docker.io/library/debian:stable bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq && apt-get install -y -qq gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf >/dev/null
  cd /tmp
  arm-linux-gnueabihf-as /src/boot/shim/leaf-boot-shim.S -o shim.o
  arm-linux-gnueabihf-objcopy -O binary shim.o /src/build/shim.bin
  echo "shim: $(wc -c < /src/build/shim.bin) bytes"
'
echo "built: $HERE/build/shim.bin"
