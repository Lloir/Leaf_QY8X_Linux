#!/bin/sh
# Build initramfs.cpio.gz from rootfs/ + a static ARM busybox (see rootfs/README.md).
set -e
HERE=$(cd "$(dirname "$0")/.." && pwd)
BB=${1:?usage: make-initramfs.sh /path/to/static-arm-busybox}
STAGE=$(mktemp -d)
mkdir -p "$STAGE"/bin "$STAGE"/dev "$STAGE"/proc "$STAGE"/sys "$STAGE"/etc "$STAGE"/sbin
cp "$BB" "$STAGE/bin/busybox"; chmod +x "$STAGE/bin/busybox"
for a in sh ls cat echo mount mknod od sed uname dmesg cut head ps; do ln -sf busybox "$STAGE/bin/$a"; done
cp "$HERE/rootfs/init" "$STAGE/init"; chmod +x "$STAGE/init"
cp "$HERE/rootfs/sd-boot-log.sh" "$STAGE/sd-boot-log.sh"
( cd "$STAGE" && find . | cpio -o -H newc --quiet | gzip -9 ) > "$HERE/boot/initramfs.cpio.gz"
rm -rf "$STAGE"; echo "wrote boot/initramfs.cpio.gz"
