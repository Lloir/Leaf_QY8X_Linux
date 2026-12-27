#!/bin/bash
set -e
WIP=$WIP; SC=$WORK
RFDIR=$SC/aa-rootfs2-dir; rm -rf "$RFDIR"; mkdir -p "$RFDIR"
echo "[1/4] armhf rootfs: AA runtime + GStreamer H.264 decode + built bins"
podman rm -f aarf2 >/dev/null 2>&1 || true
podman run --name aarf2 --platform linux/arm/v7 -v "$SC/aabuild":/work docker.io/arm32v7/debian:bookworm bash -c '
  export DEBIAN_FRONTEND=noninteractive; apt-get update -qq
  apt-get install -y --no-install-recommends \
    bluez libusb-1.0-0 usbutils kmod iproute2 procps nano libssl3 ca-certificates fontconfig udev \
    libqt5core5a libqt5gui5 libqt5widgets5 libqt5network5 libqt5qml5 libqt5quick5 libqt5quickwidgets5 \
    libqt5multimedia5 libqt5multimediawidgets5 libqt5multimedia5-plugins libqt5bluetooth5 \
    qml-module-qtquick2 qml-module-qtquick-controls2 qml-module-qtquick-window2 qml-module-qtquick-layouts \
    gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-libav gstreamer1.0-x \
    libboost-system1.74.0 libboost-log1.74.0 libboost-thread1.74.0 librtaudio6 libprotobuf32 >/dev/null 2>&1
  mkdir -p /usr/local/lib /usr/local/bin
  cp -a /work/stage/lib/libaasdk*.so* /usr/local/lib/ 2>/dev/null || true
  cp -a /work/openauto/lib/libopenauto*.so* /work/openauto/lib/libbtservice_proto.so /usr/local/lib/ 2>/dev/null || true
  cp -a /work/h264bitstream/.libs/libh264bitstream.so* /usr/local/lib/ 2>/dev/null || true
  cp -a /work/openauto/bin/autoapp /usr/local/bin/autoapp
  echo "/usr/local/lib" > /etc/ld.so.conf.d/local.conf; ldconfig
  echo "avdec_h264: $(gst-inspect-1.0 avdec_h264 2>/dev/null | grep -c Factory)"
  ldd /usr/local/bin/autoapp | grep -i "not found" || echo ALL_LIBS_RESOLVED
  echo AAROOTFS_PKG_OK'
echo "[2/4] export"; podman export aarf2 | tar -C "$RFDIR" -xf -; podman rm -f aarf2 >/dev/null 2>&1 || true
cp "$SC/vhci-create" "$RFDIR/sbin/vhci-create" 2>/dev/null; chmod +x "$RFDIR/sbin/vhci-create" 2>/dev/null || true
echo "[3/4] aa-init (udevd + linuxfb + gstreamer)"
cat > "$RFDIR/sbin/aa-init" <<'INIT'
#!/bin/sh
mount -t proc proc /proc 2>/dev/null; mount -t sysfs sys /sys 2>/dev/null; mount -t devtmpfs dev /dev 2>/dev/null
mount -t tmpfs tmpfs /tmp 2>/dev/null; mount -t tmpfs tmpfs /run 2>/dev/null
mkdir -p /tmp/runtime-root /run/udev; chmod 700 /tmp/runtime-root
/lib/systemd/systemd-udevd --daemon 2>/dev/null || udevd --daemon 2>/dev/null
udevadm trigger 2>/dev/null; udevadm settle -t 5 2>/dev/null
export HOME=/root XDG_RUNTIME_DIR=/tmp/runtime-root
export QT_QPA_PLATFORM=linuxfb QT_QUICK_BACKEND=software QT_LOGGING_RULES='qt.bluetooth.bluez=false'
export GST_REGISTRY_UPDATE=yes
echo "=== AUTOAPP-STARTING (gstreamer decode) ==="
/usr/local/bin/autoapp 2>&1 &
AP=$!; wait $AP; echo "=== autoapp exited ==="; exec /bin/sh
INIT
chmod +x "$RFDIR/sbin/aa-init"
echo "[4/4] mkfs.ext4"
rm -f "$WIP/aa-rootfs.ext4"; truncate -s 2800M "$WIP/aa-rootfs.ext4"
mkfs.ext4 -F -q -L aarootfs -d "$RFDIR" "$WIP/aa-rootfs.ext4"
echo "AAROOTFS_EXT4_OK size=$(du -h "$WIP/aa-rootfs.ext4"|cut -f1)"
