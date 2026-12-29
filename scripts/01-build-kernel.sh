#!/usr/bin/env bash
# 01-build-kernel.sh -- build the slim QY8 zImage and ARM initramfs from source
# inside a throwaway Debian container (podman or docker).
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

"$ENGINE" run --rm --security-opt label=disable \
  -v "$HERE:/src:ro" -v "$BUILD:/out" -e "KV=$KV" -e "JOBS=${JOBS:-}" \
  docker.io/library/debian:bookworm-slim bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  if [ "$(dpkg --print-architecture)" != armhf ]; then
    dpkg --add-architecture armhf
  fi
  apt-get update -qq
  apt-get install -y -qq build-essential bc bison flex libssl-dev ca-certificates patch \
      gcc-arm-linux-gnueabihf wget xz-utils device-tree-compiler >/dev/null
  mkdir -p /build/rootfs/{bin,sbin,proc,sys,dev,sd}
  install -d -m 1777 /build/packages
  cd /build/packages
  apt-get download busybox-static:armhf
  dpkg-deb -x busybox-static_*_armhf.deb busybox
  install -Dm755 busybox/bin/busybox /build/rootfs/bin/busybox
  cd /build
  readelf -h /build/rootfs/bin/busybox > busybox.elf
  readelf -l /build/rootfs/bin/busybox > busybox.phdr
  if ! grep -Eq "Class:[[:space:]]+ELF32$" busybox.elf ||
     ! grep -Eq "Machine:[[:space:]]+ARM$" busybox.elf ||
     grep -q INTERP busybox.phdr; then
    echo "expected a statically linked 32-bit ARM BusyBox" >&2
    exit 1
  fi
  install -Dm755 /src/rootfs/init /build/rootfs/init
  install -Dm755 /src/rootfs/sd-boot-log.sh /build/rootfs/sd-boot-log.sh
  dtc -q -I dts -O dtb -o qy8-boot.dtb /src/dts/qy8-boot.dts
  wget -nv "https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KV.tar.xz"
  tar xf "linux-$KV.tar.xz"
  cd "linux-$KV"
  export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
  patch --batch --forward --fuzz=0 -p1 < /src/patches/kernel/0001-qy8-linux-kernel.patch
  cp /src/kernel/qy8_linux.config .config
  make -s olddefconfig
  for option in ARM_APPENDED_DTB MSDOS_PARTITION MMC_BLOCK MMC_SDHI VFAT_FS; do
    grep -qx "CONFIG_$option=y" .config || {
      echo "missing built-in kernel option: $option" >&2
      exit 1
    }
  done
  echo "=== building zImage (embeds /build/rootfs as initramfs) ==="
  make -s -j"${JOBS:-$(nproc)}" zImage
  cp arch/arm/boot/zImage /out/zImage
  cp ../qy8-boot.dtb /out/qy8-boot.dtb
  echo "zImage: $(wc -c < arch/arm/boot/zImage) bytes"
'
# append the DTB so the kernel finds it with no bootloader help (CONFIG_ARM_APPENDED_DTB)
cat "$BUILD/zImage" "$BUILD/qy8-boot.dtb" > "$BUILD/zImage-dtb"
echo "built: $BUILD/zImage  +  $BUILD/zImage-dtb (zImage + appended DTB)"
