#!/usr/bin/env bash
# 01-build-kernel.sh -- build the slim mainline zImage with an embedded busybox
# initramfs, reproducibly, inside a throwaway Debian container (podman or docker).
#
#   Output:  build/zImage         (raw ARM zImage, ~6.6 MiB, fits the NK2 region)
#            build/zImage-dtb      (zImage with the appended DTB -- what you flash)
#
# Needs: podman (or docker) + internet (to fetch kernel.org source once).
# Everything else happens in the container; your host stays clean.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"          # repo root
KV="${KV:-6.6.63}"
ENGINE="${ENGINE:-$(command -v podman || command -v docker)}"
[ -n "$ENGINE" ] || { echo "need podman or docker"; exit 1; }
BUILD="$HERE/build"; mkdir -p "$BUILD"

# rootfs/ is the initramfs tree (busybox + /init). Fetch a static busybox if absent.
ROOTFS="$HERE/rootfs"
if [ ! -x "$ROOTFS/bin/busybox" ]; then
  echo ">> no rootfs/bin/busybox -- the build container will install busybox-static into it"
fi

"$ENGINE" run --rm -v "$HERE":/src docker.io/library/debian:stable bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq build-essential bc bison flex libssl-dev \
      gcc-arm-linux-gnueabihf wget xz-utils device-tree-compiler busybox-static cpio file >/dev/null
  KV='"$KV"'
  mkdir -p /build/rootfs
  # assemble the initramfs tree from the repo + a static busybox
  cp -a /src/rootfs/. /build/rootfs/ 2>/dev/null || true
  install -Dm755 /bin/busybox /build/rootfs/bin/busybox
  for d in bin sbin proc sys dev sd; do mkdir -p /build/rootfs/$d; done
  install -Dm755 /src/rootfs/init /build/rootfs/init
  cd /build
  [ -f linux-$KV.tar.xz ] || wget -q https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KV.tar.xz
  [ -d linux-$KV ] || tar xf linux-$KV.tar.xz
  cd linux-$KV
  export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
  cp /src/kernel/qy8_linux.config .config
  make -s olddefconfig
  echo "=== building zImage (embeds /build/rootfs as initramfs) ==="
  make -j"$(nproc)" zImage
  cp arch/arm/boot/zImage /src/build/zImage
  echo "zImage: $(wc -c < arch/arm/boot/zImage) bytes"
'
# append the DTB so the kernel finds it with no bootloader help (CONFIG_ARM_APPENDED_DTB)
cat "$BUILD/zImage" "$HERE/boot/qy8-boot.dtb" > "$BUILD/zImage-dtb"
echo "built: $BUILD/zImage  +  $BUILD/zImage-dtb (zImage + appended DTB)"
